import 'package:bolt11_decoder/bolt11_decoder.dart';
import 'package:primitives/primitives.dart';

/// The amount a Lightning invoice asks for; null when it leaves the amount to the payer, or when [text] is no invoice.
Sats? arkInvoiceAmount(String text) {
  final invoice = _decode(text);
  if (invoice == null) return null;
  final amount = invoice.amount.toRational();
  final msats =
      amount.numerator * BigInt.from(100000000000) ~/ amount.denominator;
  final sats = msatsToSats(msats.toInt());
  return sats == 0 ? null : Sats.fromInt(sats);
}

/// Whether [text] is a Lightning invoice that can no longer be paid at [now].
bool arkInvoiceExpired(String text, DateTime now) {
  final invoice = _decode(text);
  if (invoice == null) return false;
  // BOLT 11: an invoice that names no expiry lasts an hour.
  var lifetime = 3600;
  for (final tag in invoice.tags) {
    if (tag.type == 'expiry') lifetime = tag.data as int;
  }
  return invoice.timestamp.toInt() + lifetime <=
      now.millisecondsSinceEpoch ~/ 1000;
}

/// Null when [text] is no invoice, or one not decodable here: the quote decides whether it can be paid.
Bolt11PaymentRequest? _decode(String text) {
  final value = text.trim().toLowerCase();
  final invoice = value.startsWith('lightning:') ? value.substring(10) : value;
  if (!invoice.startsWith('ln')) return null;
  try {
    return Bolt11PaymentRequest(invoice);
  } catch (_) {
    return null;
  }
}
