import 'package:primitives/primitives.dart';

import '../data/owner_keychain.dart';
import '../domain/failures.dart';

/// Test-only setup and inspection of the historical owner access entries: the
/// PIN, the failed attempt count and the lockout deadline.
///
/// The closed keyspace stays closed: this exposes those three entries and no
/// other key, no storage plugin and no `OwnerKey` value.
final class LegacyAccessKeychainFixture {
  final _store = OwnerKeychain();

  Future<Result<String?, SecretFailure>> readPin() => _store.read(OwnerKey.pin);

  Future<Result<void, SecretFailure>> writePin(String pin) =>
      _store.write(OwnerKey.pin, pin);

  Future<Result<String?, SecretFailure>> readFailedAttempts() =>
      _store.read(OwnerKey.attempts);

  Future<Result<void, SecretFailure>> writeFailedAttempts(String attempts) =>
      _store.write(OwnerKey.attempts, attempts);

  Future<Result<String?, SecretFailure>> readLockedUntil() =>
      _store.read(OwnerKey.lockedUntil);

  Future<Result<void, SecretFailure>> writeLockedUntil(String epochMillis) =>
      _store.write(OwnerKey.lockedUntil, epochMillis);
}
