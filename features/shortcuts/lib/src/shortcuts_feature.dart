import 'dart:async';

import '../public/shortcuts_composition.dart';
import 'data/shortcuts_storage.dart';
import 'domain/shortcut.dart';
import 'domain/shortcuts_repository.dart';
import 'presentation/shortcuts_cubit.dart';

/// Owns the foreground choices of Wallet Home and of the Exchange home.
final class ShortcutsFeature {
  final ShortcutsCubit Function() _createShortcuts;
  final ShortcutsCubit Function() _createExchangeShortcuts;
  ShortcutsCubit? _shortcuts;
  ShortcutsCubit? _exchangeShortcuts;
  Future<void>? _closing;

  ShortcutsFeature._(this._createShortcuts, this._createExchangeShortcuts);

  static ShortcutsFeature mount({
    required bool isIOS,
    required void Function(String) warning,
    required Stream<bool> Function() exchangeVisible,
    required Stream<bool> Function() exchangeEntry,
    ShortcutsStorage storage = const SharedPreferencesShortcutsStorage(),
  }) => ShortcutsFeature._(
    () => createShortcutsCubit(
      storage: storage,
      warning: warning,
      exchangeVisible: exchangeVisible(),
      exchangeEntry: exchangeEntry(),
      defaults: isIOS ? ShortcutsLayout.iosDefaults : ShortcutsLayout.defaults,
    ),
    () => createShortcutsCubit(
      storage: storage,
      warning: warning,
      // The Exchange home is only reachable with a usable exchange.
      exchangeVisible: Stream.value(true),
      defaults: ShortcutsSurface.exchange.defaults,
      surface: ShortcutsSurface.exchange,
    ),
  );

  ShortcutsCubit get shortcuts {
    _checkOpen();
    return _shortcuts ??= _createShortcuts();
  }

  /// The Exchange home's row, created on its first use.
  ShortcutsCubit get exchangeShortcuts {
    _checkOpen();
    return _exchangeShortcuts ??= _createExchangeShortcuts();
  }

  /// Startup loads only the choices and waits for their first visibility.
  Future<void> preload() async {
    await shortcuts.load();
  }

  Future<void> close() {
    if (_closing case final closing?) return closing;
    final closing = Completer<void>();
    _closing = closing.future;
    closing.complete(_close());
    return closing.future;
  }

  Future<void> _close() async {
    await Future.wait([
      if (_shortcuts case final cubit?) cubit.close(),
      if (_exchangeShortcuts case final cubit?) cubit.close(),
    ]);
  }

  void _checkOpen() {
    if (_closing != null) throw StateError('Shortcuts feature is closed');
  }
}
