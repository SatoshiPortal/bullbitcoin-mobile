import 'package:bull_tor/tor.dart'
    show TorTransport, TorTransportConnectBudget, torConnectBudget;
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show VaultKey;

import '../entities/attempt_observation.dart';
import '../entities/encrypted_vault.dart';
import '../entities/passkey_server_keys.dart';
import '../entities/vault_key_fetch.dart';
import '../recoverbull_failure.dart';

/// One already-selected server and one flow-owned transport. A server change
/// requires a new session; in-flight operations cannot switch destinations.
/// How long one key-server operation may take before it gives up: the route's
/// Tor connect budget, which must expire first so its reason is reported, plus
/// the request itself.
Duration keyServerOperationTimeout(TorTransport? transport) =>
    (transport?.connectBudget ?? torConnectBudget) +
    const Duration(seconds: 15);

abstract interface class KeyServerRepository {
  /// When an operation started now gives up, see [keyServerOperationTimeout].
  Duration get operationTimeout;

  @useResult
  Future<Result<void, RecoverBullFailure>> probe();

  @useResult
  Future<Result<void, RecoverBullFailure>> store(
    EncryptedVault vault,
    String password,
    VaultKey key,
  );

  @useResult
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetch(
    EncryptedVault vault,
    String password,
  );

  @useResult
  Future<Result<VaultKeyFetch, RecoverBullFailure>> trash(
    EncryptedVault vault,
    String password,
  );

  /// Stores the version 2 vault key wrapped with [keys] under the vault's raw
  /// backup id. A non-passkey vault is rejected before any request.
  @useResult
  Future<Result<void, RecoverBullFailure>> storeWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
    VaultKey key,
  );

  /// Fetches and unwraps the version 2 vault key with [keys].
  @useResult
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetchWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
  );

  /// Deletes the version 2 vault key with [keys] and returns the recovered
  /// key, exactly like [trash].
  @useResult
  Future<Result<VaultKeyFetch, RecoverBullFailure>> trashWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
  );

  @useResult
  Future<Result<AttemptSnapshot, RecoverBullFailure>> attempts(
    Set<String> digests,
  );

  Future<void> close();
}
