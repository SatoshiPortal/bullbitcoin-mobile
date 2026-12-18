import 'package:primitives/primitives.dart';

import '../domain/shortcut.dart';
import '../domain/shortcuts_failure.dart';
import '../domain/shortcuts_repository.dart';
import 'shortcuts_model.dart';

final class ShortcutsRepositoryImpl implements ShortcutsRepository {
  const ShortcutsRepositoryImpl(
    this._storage, {
    this.surface = ShortcutsSurface.wallet,
  });

  static const exchangePromptKey = 'quick_actions_exchange_prompt_dismissed';
  final ShortcutsStorage _storage;

  /// The screen whose selection this saves, under its own key.
  final ShortcutsSurface surface;

  String get key => surface.storageKey;

  @override
  Future<Result<ShortcutSelection?, ShortcutsFailure>> load() async {
    try {
      final raw = await _storage.read(key);
      return Ok(
        raw == null ? null : ShortcutsModel.decode(raw).toSelection(surface),
      );
    } on Exception {
      return const Err(ShortcutsStorageFailure('read'));
    }
  }

  @override
  Future<Result<void, ShortcutsFailure>> save(
    ShortcutSelection selection,
  ) async {
    try {
      await _storage.write(
        key,
        ShortcutsModel.fromSelection(selection).encode(),
      );
      return const Ok(null);
    } on Exception {
      return const Err(ShortcutsStorageFailure('write'));
    }
  }

  @override
  Future<Result<void, ShortcutsFailure>> reset() async {
    try {
      await _storage.remove(key);
      return const Ok(null);
    } on Exception {
      return const Err(ShortcutsStorageFailure('remove'));
    }
  }

  @override
  Future<Result<bool, ShortcutsFailure>> exchangePromptDismissed() async {
    try {
      return Ok(await _storage.read(exchangePromptKey) != null);
    } on Exception {
      return const Err(ShortcutsStorageFailure('read'));
    }
  }

  @override
  Future<Result<void, ShortcutsFailure>> dismissExchangePrompt() async {
    try {
      await _storage.write(exchangePromptKey, 'true');
      return const Ok(null);
    } on Exception {
      return const Err(ShortcutsStorageFailure('write'));
    }
  }
}
