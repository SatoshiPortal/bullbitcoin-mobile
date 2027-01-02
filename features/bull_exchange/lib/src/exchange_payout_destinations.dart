import 'package:address_view/payment_destination.dart';
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart'
    show Destination, DestinationAddress, DestinationInvoice;
import 'package:flutter/widgets.dart';
import 'package:primitives/primitives.dart' show Err, Failure, Ok, Result;

import 'buy/presentation/buy_flow.dart'
    show
        BuyAddressInvalid,
        BuyInvoiceExpired,
        BuyInvoiceFraction,
        BuyLnurlUnsupported;
import 'btc_network_destination.dart';
import 'default_wallets/default_wallets_payout_fields.dart';

/// Exchange forms use the same parser, scanner and viewer as Wallet and Send.
TextInputType _keyboard(BtcNetwork type) => type == BtcNetwork.lightning
    ? TextInputType.emailAddress
    : TextInputType.text;

/// Default payout and Auto Buy destinations. A recognised address shows
/// whole: it is verified before it is saved.
final DefaultWalletsPayoutFields exchangePayoutFields = (
  validate: (type, raw) async => (await const PaymentDestinations().validate(
    raw,
    acceptedTypes: {type.destinationType},
  ))?.address,
  buildField:
      ({
        required type,
        required value,
        required label,
        required hint,
        required enabled,
        required onChanged,
        required onValidationChanged,
      }) => PaymentDestinationField(
        value: value,
        label: label,
        hint: hint,
        acceptedTypes: {type.destinationType},
        keyboardType: _keyboard(type),
        enabled: enabled,
        onChanged: onChanged,
        onValidationChanged: onValidationChanged,
      ),
);

/// Buy, DCA and limit-order destinations; LNURL is accepted for every
/// payout type. A recognised address shows whole, to be verified.
Widget exchangePurchasePayoutField({
  required BtcNetwork type,
  required String value,
  required String label,
  required String hint,
  required bool enabled,
  required ValueChanged<String> onChanged,
  required ValueChanged<String?> onValidated,
}) => PaymentDestinationField(
  value: value,
  label: label,
  hint: hint,
  enabled: enabled,
  acceptedTypes: {type.destinationType},
  keyboardType: _keyboard(type),
  onChanged: onChanged,
  onValidated: (destination) => onValidated(destination?.address),
);

/// The destination [raw] names for Buy.
Future<Result<Destination, Failure>> validateExchangeDestination(
  String raw, {
  required bool isTestnet,
}) async => exchangeDestinationOf(
  await const PaymentDestinations().validate(
    raw,
    acceptedTypes: PaymentDestinationType.values.toSet(),
  ),
  isTestnet: isTestnet,
);

/// What the exchange can pay of [parsed], or why it cannot.
Result<Destination, Failure> exchangeDestinationOf(
  PaymentDestination? parsed, {
  required bool isTestnet,
}) {
  if (parsed == null) return const Err(BuyAddressInvalid());
  if (parsed.isLnurl) return const Err(BuyLnurlUnsupported());
  final PaymentDestination(:type, :address, :amountSat, :expiresAt) = parsed;
  if (type != PaymentDestinationType.lightningAddress &&
      parsed.isTestnet != isTestnet) {
    return const Err(BuyAddressInvalid());
  }
  switch (type) {
    case PaymentDestinationType.bitcoin:
      return Ok(DestinationAddress(BtcNetwork.bitcoin, address));
    case PaymentDestinationType.liquid:
      return Ok(DestinationAddress(BtcNetwork.liquid, address));
    case PaymentDestinationType.lightningAddress:
      return Ok(DestinationAddress(BtcNetwork.lightning, address));
    case PaymentDestinationType.lightningInvoice:
      // The exchange checks an invoice only when it pays it, and then pays
      // exactly whole sats.
      if (parsed.hasFraction) return const Err(BuyInvoiceFraction());
      if (expiresAt != null && !clock.now().isBefore(expiresAt)) {
        return const Err(BuyInvoiceExpired());
      }
      return Ok(
        DestinationInvoice(address, amountSat: amountSat, expiresAt: expiresAt),
      );
  }
}
