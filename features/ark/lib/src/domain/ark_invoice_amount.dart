import 'package:bolt11_decoder/bolt11_decoder.dart';
import 'package:primitives/primitives.dart';

/// The amount a Lightning invoice asks for; null when it leaves the amount to the payer, or when [text] is no invoice.
Sats? arkInvoiceAmount(String text) {
  final value = text.trim().toLowerCase();
  final invoice = value.startsWith('lightning:') ? value.substring(10) : value;
  if (!invoice.startsWith('ln')) return null;
  try {
    final amount = Bolt11PaymentRequest(invoice).amount.toRational();
    final msats =
        amount.numerator * BigInt.from(100000000000) ~/ amount.denominator;
    final sats = msatsToSats(msats.toInt());
    return sats == 0 ? null : Sats.fromInt(sats);
  } catch (_) {
    // Not decodable here: the quote decides whether it can be paid.
    return null;
  }
}
