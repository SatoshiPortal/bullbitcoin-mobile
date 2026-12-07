import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:primitives/primitives.dart';

import '../domain/quick_action.dart';
import '../domain/quick_actions_failure.dart';
import '../domain/usecases/load_quick_actions_usecase.dart';
import '../domain/usecases/reset_quick_actions_usecase.dart';
import '../domain/usecases/save_quick_actions_usecase.dart';

final class QuickActionsState {
  const QuickActionsState({
    required this.available,
    this.surface = QuickActionsSurface.wallet,
    this.defaults = QuickActionsLayout.defaults,
    this.selection,
    this.initialized = false,
    this.saving = false,
    this.draft,
    this.revision = 0,
  });
  final Set<QuickAction> available;

  /// The screen whose row this is.
  final QuickActionsSurface surface;

  /// The Home row shown while no selection is saved.
  final List<QuickAction> defaults;
  final QuickActionSelection? selection;
  final bool initialized;
  final bool saving;
  final QuickActionSelection? draft;
  final int revision;
}

final class QuickActionsCubit extends Cubit<QuickActionsState> {
  QuickActionsCubit({
    required this._load,
    required this._save,
    required this._reset,
    required this._warning,
    required Stream<bool> exchangeVisible,
    Stream<bool> exchangeEntry = const Stream.empty(),
    List<QuickAction> defaults = QuickActionsLayout.defaults,
    QuickActionsSurface surface = QuickActionsSurface.wallet,
  }) : _defaults = defaults,
       _surface = surface,
       super(
         QuickActionsState(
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
      QuickActionsState(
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
  final List<QuickAction> _defaults;
  final QuickActionsSurface _surface;
  final LoadQuickActionsUsecase _load;
  final SaveQuickActionsUsecase _save;
  final ResetQuickActionsUsecase _reset;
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
  static Set<QuickAction> _available(
    QuickActionsSurface surface, {
    required bool visible,
    required bool entry,
  }) => Set.unmodifiable(
    surface.actions.where(
      (action) => switch (surface) {
        QuickActionsSurface.exchange => true,
        QuickActionsSurface.wallet => switch (action) {
          QuickAction.pay => visible,
          QuickAction.exchange => visible || entry,
          _ => true,
        },
      },
    ),
  );

  Future<QuickActionSelection?> load() async {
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
    QuickActionSelection? selection;
    switch (result) {
      case Ok(:final value):
        selection = value;
      case Err():
        _warning('Could not read quick actions preference; using defaults');
    }
    emit(
      QuickActionsState(
        available: state.available,
        surface: _surface,
        defaults: _defaults,
        selection: selection,
        initialized: true,
        draft: selection ?? QuickActionSelection(_defaults),
        revision: state.revision,
      ),
    );
    return selection;
  }

  Future<Result<void, QuickActionsFailure>> save(
    QuickActionSelection selection,
  ) => _enqueue(() => _save.execute(selection), selection);
  Future<Result<void, QuickActionsFailure>> reset() =>
      _enqueue(_reset.execute, null);
  Future<Result<void, QuickActionsFailure>> _enqueue(
    Future<Result<void, QuickActionsFailure>> Function() operation,
    QuickActionSelection? selection,
  ) {
    _generation++;
    final result = _pendingWrite.then((_) async {
      final previous = state.draft;
      if (!isClosed) {
        emit(
          QuickActionsState(
            available: state.available,
            surface: _surface,
            defaults: _defaults,
            selection: state.selection,
            initialized: state.initialized,
            saving: true,
            draft: selection ?? QuickActionSelection(_defaults),
            revision: state.revision,
          ),
        );
      }
      final outcome = await operation();
      if (!isClosed) {
        final succeeded = outcome is Ok<void, QuickActionsFailure>;
        emit(
          QuickActionsState(
            available: state.available,
            surface: _surface,
            defaults: _defaults,
            selection: succeeded ? selection : state.selection,
            initialized: succeeded || state.initialized,
            draft: succeeded
                ? (selection ?? QuickActionSelection(_defaults))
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
