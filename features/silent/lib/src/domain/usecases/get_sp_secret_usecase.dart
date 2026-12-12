import 'package:silent/src/domain/silent_failure.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';

typedef ReadSilentFingerprint = Future<Result<Fingerprint?, Failure>> Function(
  BitcoinNetwork network,
);

/// The secret a Silent Payments account is opened from: the one behind the
/// default Bitcoin wallet of the account's own network.
///
/// A handle, never the words: `Secret.silentPaymentsAccount` hands the BIP39 seed to bwk
/// inside the package. Every failure carries fixed text, since this is the
/// seed path.
class GetSpSecretUsecase {
  final ReadSilentFingerprint _readDefaultFingerprint;
  final Secrets _secrets;

  GetSpSecretUsecase({
    required this._readDefaultFingerprint,
    required this._secrets,
  });

  @useResult
  Future<Result<Secret, SilentFailure>> execute(BitcoinNetwork network) async {
    if (!NetworkCapabilities.supports(
      network,
      NetworkCapability.silentPayments,
    )) {
      return const Err(SilentUnsupportedNetwork());
    }
    // Defaults need not share a seed: use the one for the network SP scans.
    final id = (await _readDefaultFingerprint(network))
        .fold((value) => value, (_) => null);
    if (id == null) {
      return const Err(SilentUnexpected('SP secret lookup failed'));
    }

    switch (await _secrets.fetch(id)) {
      case Ok(:final value):
        return Ok(value);
      case Err():
        return const Err(SilentUnexpected('SP secret lookup failed'));
    }
  }
}

/// Resolve the local Bitcoin default from the currently authorized view.
ReadSilentFingerprint readSilentDefaultFromInventory(
  WalletInventory inventory,
) => (network) async {
  if (!NetworkCapabilities.supports(
    network,
    NetworkCapability.silentPayments,
  )) {
    return const Ok(null);
  }
  return switch (await inventory.walletsForNetwork(network)) {
    Ok(value: final selection)
        when network == BitcoinNetwork.regtest && selection.isComplete =>
      _readRegtestDefault(selection),
    Ok(value: final selection) when selection.isComplete =>
      switch (selection.defaults.firstOrNull) {
        null => const Ok(null),
        WalletRegistration(masterFingerprint: final Fingerprint fingerprint) =>
          Ok(fingerprint),
        _ => const Err(UnreadableWalletFailure()),
      },
    Ok() => const Err(UnreadableWalletFailure()),
    Err(:final failure) => Err(failure),
  };
};

Result<Fingerprint?, Failure> _readRegtestDefault(WalletSelection selection) {
  if (selection.defaults.length > 1) {
    return const Err(UnreadableWalletFailure());
  }
  // A watch-only origin is public metadata, not a reference to a local seed.
  return switch (selection.defaultWallet) {
    null => const Ok(null),
    WalletRegistration(
      network: BitcoinNetwork.regtest,
      signer: WalletSigner.local,
      secretFingerprint: final Fingerprint fingerprint,
    ) =>
      Ok(fingerprint),
    WalletRegistration(
      network: BitcoinNetwork.regtest,
      signer: WalletSigner.none || WalletSigner.remote,
    ) =>
      const Ok(null),
    _ => const Err(UnreadableWalletFailure()),
  };
}
