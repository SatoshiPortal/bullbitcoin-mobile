import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:primitives/primitives.dart';

import '../domain/shortcut.dart';
import '../domain/shortcuts_failure.dart';
import '../domain/usecases/load_shortcuts_usecase.dart';
import '../domain/usecases/reset_shortcuts_usecase.dart';
import '../domain/usecases/save_shortcuts_usecase.dart';

final class ShortcutsState {
  const ShortcutsState({
    required this.available,
    this.surface = ShortcutsSurface.wallet,
    this.defaults = ShortcutsLayout.defaults,
    this.selection,
    this.initialized = false,
    this.saving = false,
    this.draft,
    this.revision = 0,
  });
  final Set<Shortcut> available;

  /// The screen whose row this is.
  final ShortcutsSurface surface;

  /// The Home row shown while no selection is saved.
  final List<Shortcut> defaults;
  final ShortcutSelection? selection;
  final bool initialized;
  final bool saving;
  final ShortcutSelection? draft;
  final int revision;
}

final class ShortcutsCubit extends Cubit<ShortcutsState> {
  ShortcutsCubit({
    required this._load,
    required this._save,
    required this._reset,
    required this._warning,
    required Stream<bool> exchangeVisible,
    Stream<bool> exchangeEntry = const Stream.empty(),
    List<Shortcut> defaults = ShortcutsLayout.defaults,
    ShortcutsSurface surface = ShortcutsSurface.wallet,
  }) : _defaults = defaults,
       _surface = surface,
       super(
         ShortcutsState(
           available: _available(surface, visible: false, entry: false),
           surface: surface,
           defaults: defaults,
         ),
       ) {
    _entry = exchangeEntry.listen((entry) {
      _exchangeEntry = entry;
      _publishAvailable();
    });
    _visibility = exchangeVisible.listen(
      (visible) {
        _applyVisibility(visible);
      },
      onDone: () {
        if (!_firstVisibility.isCompleted) _firstVisibility.complete();
      },
      onError: (Object error) {
        _warning(
          'Could not observe quick action visibility; hiding exchange actions',
        );
        _applyVisibility(false);
      },
    );
  }

  void _applyVisibility(bool visible) {
    if (isClosed) return;
    if (!_firstVisibility.isCompleted) _firstVisibility.complete();
    _exchangeVisible = visible;
    _publishAvailable();
  }

  void _publishAvailable() {
    if (isClosed) return;
    emit(
      ShortcutsState(
        available: _available(
          _surface,
          visible: _exchangeVisible,
          entry: _exchangeEntry,
        ),
        surface: _surface,
        defaults: _defaults,
        selection: state.selection,
        initialized: state.initialized,
        saving: state.saving,
        draft: state.draft,
        revision: state.revision,
      ),
    );
  }

  final _firstVisibility = Completer<void>();
  final List<Shortcut> _defaults;
  final ShortcutsSurface _surface;
  final LoadShortcutsUsecase _load;
  final SaveShortcutsUsecase _save;
  final ResetShortcutsUsecase _reset;
  final void Function(String) _warning;
  late final StreamSubscription<bool> _visibility;
  late final StreamSubscription<bool> _entry;
  bool _exchangeVisible = false;
  bool _exchangeEntry = false;
  Future<void> _pendingWrite = Future.value();
  int _generation = 0;

  /// Each surface offers only its own actions. On Wallet Home, Pay needs a
  /// usable exchange and the exchange entry also shows while the exchange is
  /// off but could be activated; the Exchange home is the usable exchange.
  static Set<Shortcut> _available(
    ShortcutsSurface surface, {
    required bool visible,
    required bool entry,
  }) => Set.unmodifiable(
    surface.actions.where(
      (action) => switch (surface) {
        ShortcutsSurface.exchange => true,
        ShortcutsSurface.wallet => switch (action) {
          Shortcut.pay => visible,
          Shortcut.exchange => visible || entry,
          _ => true,
        },
      },
    ),
  );

  Future<ShortcutSelection?> load() async {
    await _firstVisibility.future;
    if (isClosed) return state.selection;
    if (state.initialized) return state.selection;
    final generation = _generation;
    final result = await _load.execute();
    if (isClosed) return state.selection;
    if (_generation != generation) {
      await _pendingWrite;
      if (!isClosed && !state.initialized) return load();
      return state.selection;
    }
    ShortcutSelection? selection;
    switch (result) {
      case Ok(:final value):
        selection = value;
      case Err():
        _warning('Could not read quick actions preference; using defaults');
    }
    emit(
      ShortcutsState(
        available: state.available,
        surface: _surface,
        defaults: _defaults,
        selection: selection,
        initialized: true,
        draft: selection ?? ShortcutSelection(_defaults),
        revision: state.revision,
      ),
    );
    return selection;
  }

  Future<Result<void, ShortcutsFailure>> save(ShortcutSelection selection) =>
      _enqueue(() => _save.execute(selection), selection);
  Future<Result<void, ShortcutsFailure>> reset() =>
      _enqueue(_reset.execute, null);
  Future<Result<void, ShortcutsFailure>> _enqueue(
    Future<Result<void, ShortcutsFailure>> Function() operation,
    ShortcutSelection? selection,
  ) {
    _generation++;
    final result = _pendingWrite.then((_) async {
      final previous = state.draft;
      if (!isClosed) {
        emit(
          ShortcutsState(
            available: state.available,
            surface: _surface,
            defaults: _defaults,
            selection: state.selection,
            initialized: state.initialized,
            saving: true,
            draft: selection ?? ShortcutSelection(_defaults),
            revision: state.revision,
          ),
        );
      }
      final outcome = await operation();
      if (!isClosed) {
        final succeeded = outcome is Ok<void, ShortcutsFailure>;
        emit(
          ShortcutsState(
            available: state.available,
            surface: _surface,
            defaults: _defaults,
            selection: succeeded ? selection : state.selection,
            initialized: succeeded || state.initialized,
            draft: succeeded
                ? (selection ?? ShortcutSelection(_defaults))
                : previous,
            revision: state.revision + (succeeded ? 1 : 0),
          ),
        );
      }
      return outcome;
    });
    _pendingWrite = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  @override
  Future<void> close() async {
    await _visibility.cancel();
    await _entry.cancel();
    await super.close();
    if (!_firstVisibility.isCompleted) _firstVisibility.complete();
  }
}
