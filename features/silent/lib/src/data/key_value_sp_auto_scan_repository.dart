import 'dart:async';

import 'package:secrets/secrets.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/repositories/sp_auto_scan_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';

class KeyValueSpAutoScanRepository implements SpAutoScanRepository {
  final SilentPaymentKeychain _storage;

  // Enabled until storage or the user says otherwise, so a read before warmUp
  // never has to guess.
  bool _isEnabled = true;
  // An explicit opt-out takes effect for the rest of this session even if
  // the keystore fails to save it. Only a newer, explicit opt-in may undo it.
  bool _sessionOptOut = false;
  int _writeRevision = 0;
  Future<void> _pendingWrite = Future.value();
  final StreamController<bool> _changes = StreamController<bool>.broadcast();

  KeyValueSpAutoScanRepository({required this._storage});

  @override
  bool get isEnabledNow => _isEnabled;

  @override
  Stream<bool> get changes => _changes.stream;

  void _set(bool isEnabled) {
    if (isEnabled == _isEnabled) return;
    _isEnabled = isEnabled;
    _changes.add(isEnabled);
  }

  @override
  Future<Result<void, SilentFailure>> warmUp() async {
    final revision = _writeRevision;
    await _pendingWrite;
    if (revision != _writeRevision || _sessionOptOut) return const Ok(null);
    switch (await _storage.readAutoScan()) {
      case Err():
        return const Err(SilentUnexpected('Silent auto-scan read failed'));
      case Ok(value: final stored):
        if (revision == _writeRevision) {
          _set(stored == null || stored.isEmpty || stored == 'true');
        }
        return const Ok(null);
    }
  }

  @override
  Future<Result<void, SilentFailure>> save({required bool isEnabled}) {
    _writeRevision++;
    _sessionOptOut = !isEnabled;
    _set(isEnabled);
    final write = _pendingWrite.then((_) async {
      return (await _storage.writeAutoScan(
        '$isEnabled',
      )).mapErr((_) => const SilentUnexpected('Silent auto-scan write failed'));
    });
    _pendingWrite = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return write;
  }
}
