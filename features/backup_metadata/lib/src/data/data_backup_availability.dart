import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:primitives/primitives.dart';

import '../domain/backup_metadata_failure.dart';
import '../domain/usecases/read_data_backup_flag_usecase.dart';
import '../domain/usecases/set_data_backup_flag_usecase.dart';

/// Whether Data backup is offered anywhere in the app.
///
/// It is the module's own persistent switch, honoured only while the
/// developer options are on. Every consumer listens to [listenable]; none
/// reads the developer options itself. A backup already configured keeps
/// running either way, because only the screens depend on this value.
///
/// Until the stored switch is read the value is false but [isLoaded] is too:
/// a flow waits for [resolve] instead of mistaking loading for disabled.
final class DataBackupAvailability {
  final ReadDataBackupFlagUsecase _read;
  final SetDataBackupFlagUsecase _set;
  final ValueNotifier<bool> _effective = ValueNotifier(false);
  final ValueNotifier<bool> _developer = ValueNotifier(false);
  final Completer<void> _loaded = Completer<void>();
  StreamSubscription<bool>? _subscription;
  bool _enabled = false;
  bool _disposed = false;

  DataBackupAvailability(
    this._read,
    this._set, {
    required bool developerOptions,
    required Stream<bool> developerOptionsChanges,
  }) {
    _developer.value = developerOptions;
    _subscription = developerOptionsChanges.listen((value) {
      _developer.value = value;
      _publish();
    });
  }

  /// The effective value: the stored switch and the developer options.
  ValueListenable<bool> get listenable => _effective;

  /// The stored switch alone, as the settings row shows it: the last value
  /// the journal confirmed.
  bool get enabled => _enabled;

  /// Whether the developer options are on, for the row that owns the switch.
  ValueListenable<bool> get developerOptions => _developer;

  bool get isLoaded => _loaded.isCompleted;

  /// Reads the stored switch. An unreadable journal leaves it off.
  Future<Result<void, BackupMetadataFailure>> load() async {
    final read = await _read.execute();
    if (_disposed) return const Ok(null);
    if (read case Ok(:final value)) _enabled = value;
    _publish();
    if (!_loaded.isCompleted) _loaded.complete();
    return read.map((_) {});
  }

  /// The effective value once the stored switch is known, or false after
  /// [timeout]: a slow journal must not block a flow.
  Future<bool> resolve({Duration timeout = const Duration(seconds: 2)}) async {
    if (!_loaded.isCompleted) {
      await _loaded.future.timeout(timeout, onTimeout: () {});
    }
    return _effective.value;
  }

  /// Persists the switch. On failure the last confirmed value stays.
  Future<Result<void, BackupMetadataFailure>> setEnabled(bool value) async {
    final written = await _set.execute(value);
    if (written is Ok<void, BackupMetadataFailure> && !_disposed) {
      _enabled = value;
      _publish();
    }
    return written;
  }

  void _publish() => _effective.value = _enabled && _developer.value;

  Future<void> dispose() async {
    _disposed = true;
    await _subscription?.cancel();
    _effective.dispose();
    _developer.dispose();
  }
}
