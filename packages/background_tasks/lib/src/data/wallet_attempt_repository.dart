import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/background_tasks_failure.dart';

final class WalletAttemptRepository {
  static const _key = 'background_wallet_last_attempt';

  const WalletAttemptRepository();

  @useResult
  Future<Result<DateTime?, BackgroundTasksFailure>> read() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.reload();
      final stamp = preferences.get(_key);
      return Ok(stamp is String ? DateTime.tryParse(stamp) : null);
    } on Exception {
      return const Err(BackgroundTasksStorageFailure());
    }
  }

  @useResult
  Future<Result<void, BackgroundTasksFailure>> record(DateTime attempt) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return await preferences.setString(_key, _encode(attempt))
          ? const Ok(null)
          : const Err(BackgroundTasksStorageFailure());
    } on Exception {
      return const Err(BackgroundTasksStorageFailure());
    }
  }

  @useResult
  Future<Result<void, BackgroundTasksFailure>> restore(
    DateTime? previous, {
    required DateTime replacing,
  }) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.reload();
      if (preferences.get(_key) != _encode(replacing)) return const Ok(null);

      final restored = previous == null
          ? await preferences.remove(_key)
          : await preferences.setString(_key, _encode(previous));
      return restored
          ? const Ok(null)
          : const Err(BackgroundTasksStorageFailure());
    } on Exception {
      return const Err(BackgroundTasksStorageFailure());
    }
  }

  static String _encode(DateTime attempt) => attempt.toUtc().toIso8601String();
}
