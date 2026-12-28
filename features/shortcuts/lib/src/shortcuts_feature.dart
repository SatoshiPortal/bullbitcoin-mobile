import 'dart:async';

import '../public/shortcuts_composition.dart';
import 'data/shortcuts_storage.dart';
import 'domain/shortcut.dart';
import 'domain/shortcuts_repository.dart';
import 'presentation/shortcuts_cubit.dart';

/// Owns the foreground choices of Wallet Home.
final class ShortcutsFeature {
  final ShortcutsCubit Function() _createShortcuts;
  ShortcutsCubit? _shortcuts;
  Future<void>? _closing;

  ShortcutsFeature._(this._createShortcuts);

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
  );

  ShortcutsCubit get shortcuts {
    _checkOpen();
    return _shortcuts ??= _createShortcuts();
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
    await _shortcuts?.close();
  }

  void _checkOpen() {
    if (_closing != null) throw StateError('Shortcuts feature is closed');
  }
}
