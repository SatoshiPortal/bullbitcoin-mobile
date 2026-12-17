import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'shortcut.dart';
import 'shortcuts_failure.dart';

/// Host adapter for an installation-wide string preference.
abstract interface class ShortcutsStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

abstract interface class ShortcutsRepository {
  @useResult
  Future<Result<ShortcutSelection?, ShortcutsFailure>> load();
  @useResult
  Future<Result<void, ShortcutsFailure>> save(ShortcutSelection selection);
  @useResult
  Future<Result<void, ShortcutsFailure>> reset();
  @useResult
  Future<Result<bool, ShortcutsFailure>> exchangePromptDismissed();
  @useResult
  Future<Result<void, ShortcutsFailure>> dismissExchangePrompt();
}
