import 'package:satoshifier/satoshifier.dart';

import 'payment_destination.dart';

/// Narrows what Satoshifier reads to the destination capabilities of a form.
final class ValidatePaymentDestinationUsecase {
  final Future<Satoshifier> Function(String) _parse;

  const ValidatePaymentDestinationUsecase({this._parse = Satoshifier.parse});

  Future<PaymentDestination?> execute(
    String raw, {
    required Set<PaymentDestinationType> acceptedTypes,
    bool allowLnurl = true,
  }) async {
    if (raw.trim().isEmpty) return null;
    try {
      final parsed = await _parse(raw);
      final payment = parsed is Bip21 ? await parsed.payable() : parsed;
      final destination = switch (payment) {
        BitcoinAddress(:final address, :final network) => PaymentDestination(
          raw: raw,
          address: address,
          type: PaymentDestinationType.bitcoin,
          isTestnet: network.isTestnet,
        ),
        LiquidAddress(:final address, :final network) => PaymentDestination(
          raw: raw,
          address: address,
          type: PaymentDestinationType.liquid,
          isTestnet: network.isTestnet,
        ),
        Lnurl(:final address) => PaymentDestination(
          raw: raw,
          address: address,
          type: PaymentDestinationType.lightningAddress,
          isLnurl: !address.contains('@'),
        ),
        Bolt11(
          :final invoice,
          :final sats,
          :final msats,
          :final expiresAt,
          :final isTestnet,
        ) =>
          PaymentDestination(
            raw: raw,
            address: invoice,
            type: PaymentDestinationType.lightningInvoice,
            // An invoice without an amount decodes to zero.
            amountSat: sats == 0 ? null : sats,
            isTestnet: isTestnet,
            hasFraction: msats % 1000 != 0,
            expiresAt: DateTime.fromMillisecondsSinceEpoch(
              expiresAt * 1000,
              isUtc: true,
            ),
          ),
        Bip21(:final address?, :final network?, :final sats) =>
          PaymentDestination(
            raw: raw,
            address: address,
            type: network.isBitcoin
                ? PaymentDestinationType.bitcoin
                : PaymentDestinationType.liquid,
            // A link without an amount reads as zero.
            amountSat: sats == 0 ? null : sats,
            isTestnet: network.isTestnet,
          ),
        _ => null,
      };
      if (destination == null ||
          !acceptedTypes.contains(destination.type) ||
          (!allowLnurl && destination.isLnurl)) {
        return null;
      }
      return destination;
    } on Error {
      rethrow;
    } catch (_) {
      return null;
    }
  }
}
