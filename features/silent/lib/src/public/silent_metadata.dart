import 'package:secrets/secrets.dart' show SecretExtension;
import 'package:primitives/primitives.dart';
import 'package:silent/src/data/mappers/sp_network_mapper.dart';
import 'package:silent/src/domain/entities/sp_update.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/domain/usecases/create_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_feature_gate_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_secret_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_wallet_usecase.dart';

typedef SilentRecoveryAccount = ({String address, int scanFloor});

/// Public metadata for the locally configured account. Every effect belongs to
/// the active view, its default seed and the active Bitcoin network.
final class SilentMetadata {
  final GetSpFeatureGateUsecase _gate;
  final ReadSilentFingerprint _default;
  final GetSpSecretUsecase _secret;
  final GetSpWalletUsecase _wallet;
  final SpAccountRepository _account;
  final CreateSpWalletUsecase _create;

  SilentMetadata({
    required this._gate,
    required ReadSilentFingerprint readDefault,
    required this._secret,
    required this._wallet,
    required this._account,
    required this._create,
  }) : _default = readDefault;

  static const _unavailable = SilentUnexpected('Silent account scope changed');

  /// Emitted after the account is created, restored or revoked: exactly what
  /// this feature archives. Balances and chain-tip moves carry no backed-up
  /// metadata and are not forwarded. The event carries no account or secret.
  Stream<void> get setupChanges => _account.updates
      .where((update) => update is SilentSetupChanged)
      .map<void>((_) {});

  Future<Result<SilentRecoveryAccount?, SilentFailure>> capture({
    required BitcoinNetwork network,
    required Fingerprint parent,
    required bool Function() current,
  }) async {
    if (!current()) return const Err(_unavailable);
    switch (await _gate.check(network: network)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: false):
        return const Ok(null);
      case Ok():
        break;
    }
    switch (await _default(network)) {
      case Err():
        return const Err(_unavailable);
      case Ok(:final value) when value != parent:
        return const Ok(null);
      case Ok():
        break;
    }
    if (!current()) return const Err(_unavailable);
    final wallet = await _wallet.execute();
    switch (wallet) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: null):
        return const Ok(null);
      case Ok(value: final snapshot?):
        if (!current() || snapshot.network != network) {
          return const Err(_unavailable);
        }
        final address = await _address(parent, network, current);
        if (address case Err(:final failure)) return Err(failure);
        if (address case Ok(:final value) when value != snapshot.spAddress) {
          return const Err(_unavailable);
        }
        if (!current() || _account.teardownInProgress) {
          return const Err(_unavailable);
        }
        return _account.minBirthdayHeight().map(
          (floor) => (address: snapshot.spAddress, scanFloor: floor),
        );
    }
  }

  Future<Result<void, SilentFailure>> restore({
    required BitcoinNetwork network,
    required Fingerprint parent,
    required SilentRecoveryAccount account,
    required bool Function() current,
  }) async {
    final defaults = SpConfig.staticDefaults(network);
    if (defaults == null || !current()) return const Err(_unavailable);
    final derived = await _address(parent, network, current);
    if (derived case Err(:final failure)) return Err(failure);
    if (derived case Ok(:final value) when value != account.address) {
      return const Err(_unavailable);
    }
    final existing = await capture(
      network: network,
      parent: parent,
      current: current,
    );
    switch (existing) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final live?):
        return live.address == account.address && current()
            ? const Ok(null)
            : const Err(_unavailable);
      case Ok():
        break;
    }
    if (!current()) return const Err(_unavailable);
    // A restored account starts with no cursor. The owner uses its local
    // protocol floor; an archived height can never skip historical payments.
    return _create.execute(
      network: network,
      blindbitUrl: defaults.blindbitUrl,
      electrumUrl: defaults.electrumUrl,
      scanFromNow: false,
      recovery: (parent: parent, current: current),
    );
  }

  Future<Result<String, SilentFailure>> _address(
    Fingerprint parent,
    BitcoinNetwork network,
    bool Function() current,
  ) async {
    if (!current()) return const Err(_unavailable);
    final result = await _secret.execute(network);
    switch (result) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final secret):
        if (!current() || secret.id != parent) return const Err(_unavailable);
        final address = await secret.silentPayments.publicAddress(
          network: SpNetworkMapper.toFfi(network),
        );
        if (!current()) return const Err(_unavailable);
        return address.mapErr((_) => _unavailable);
    }
  }
}
