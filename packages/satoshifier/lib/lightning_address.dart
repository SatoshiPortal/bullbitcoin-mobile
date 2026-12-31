import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/boltz.dart' show BoltzError, Chain, Lnurl;

import 'payment_request.dart';

sealed class LightningAddressFailure extends Failure {
  const LightningAddressFailure();
}

final class LightningAddressDescriptionHashMismatch
    extends LightningAddressFailure {
  const LightningAddressDescriptionHashMismatch();
}

final class LightningAddressProviderRejected extends LightningAddressFailure {
  const LightningAddressProviderRejected();
}

final class InvalidLightningAddressInvoice extends LightningAddressFailure {
  const InvalidLightningAddressInvoice();
}

final class LightningAddressUnavailable extends LightningAddressFailure {
  const LightningAddressUnavailable();
}

@visibleForTesting
LightningAddressFailure mapBoltzLnurlError(BoltzError error) =>
    switch ((error.kind, error.causeKind)) {
      ('Lnurl', 'DescriptionHashMismatch') =>
        const LightningAddressDescriptionHashMismatch(),
      ('Lnurl', 'ProviderRejected') => const LightningAddressProviderRejected(),
      (
        'Lnurl',
        'AmountMismatch' ||
            'WrongNetwork' ||
            'InvoiceExpired' ||
            'InvalidInvoice' ||
            'InsecureUrl' ||
            'LocalAddress',
      ) =>
        const InvalidLightningAddressInvoice(),
      _ => const LightningAddressUnavailable(),
    };

/// Resolves a Lightning address to an invoice for the requested amount on the
/// Lightning network of [network].
Future<Result<Bolt11PaymentRequest, LightningAddressFailure>>
resolveLightningAddress(String address, Sats amount, Network network) async {
  final chain = switch (network.env) {
    NetworkEnv.mainnet => Chain.bitcoin,
    NetworkEnv.testnet => Chain.bitcoinTestnet,
    NetworkEnv.regtest => Chain.bitcoinRegtest,
    NetworkEnv.signet => null,
  };
  if (amount.value <= BigInt.zero || chain == null) {
    return const Err(InvalidLightningAddressInvoice());
  }
  try {
    final invoice = await Lnurl(value: address)
        .fetchInvoice(msats: amount.value * BigInt.from(1000), chain: chain);
    final request = await PaymentRequest.parse(invoice.toLowerCase());
    return switch (request) {
      final Bolt11PaymentRequest request
          when BigInt.from(request.amountSat) == amount.value =>
        Ok(request),
      _ => _invalidInvoice(),
    };
  } on BoltzError catch (error) {
    final failure = mapBoltzLnurlError(error);
    log.warning(
      'Lightning address resolution failed category=${failure.runtimeType}',
    );
    return Err(failure);
  } on Exception catch (error) {
    return _unavailable(error);
  }
}

// Support diagnostics carry only the failure category: never the address, the
// invoice or an error message that may quote them.
Err<Bolt11PaymentRequest, LightningAddressFailure> _invalidInvoice() {
  log.warning('Lightning address returned an invalid invoice');
  return const Err(InvalidLightningAddressInvoice());
}

Err<Bolt11PaymentRequest, LightningAddressFailure> _unavailable(Object error) {
  log.warning('Lightning address unavailable error=${error.runtimeType}');
  return const Err(LightningAddressUnavailable());
}
