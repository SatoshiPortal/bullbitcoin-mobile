import 'package:address_view/payment_destination.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter/widgets.dart';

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
        required hint,
        required enabled,
        required onChanged,
        required onValidationChanged,
      }) => PaymentDestinationField(
        value: value,
        hint: hint,
        acceptedTypes: {type.destinationType},
        keyboardType: _keyboard(type),
        enabled: enabled,
        fullAddress: true,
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
  fullAddress: true,
  acceptedTypes: {type.destinationType},
  keyboardType: _keyboard(type),
  onChanged: onChanged,
  onValidated: (destination) => onValidated(destination?.address),
);

/// Validates a Bitcoin destination for Buy.
Future<String?> validateExchangeBitcoinAddress(String raw) async =>
    (await const PaymentDestinations().validate(
      raw,
      acceptedTypes: const {PaymentDestinationType.bitcoin},
    ))?.address;
