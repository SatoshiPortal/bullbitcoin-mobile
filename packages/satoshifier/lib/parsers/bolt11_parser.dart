import 'package:rust_bindings/boltz.dart' as boltz;
import 'package:satoshifier/satoshifier.dart';

class Bolt11Parser {
  static Future<Satoshifier> parse(String data) async {
    // The checksum covers the lowercase form, so an invoice from an uppercase
    // QR code reads the same as the text it encodes.
    final input = Utils.withoutLightningScheme(data).toLowerCase();
    final invoice = await boltz.DecodedInvoice.fromString(s: input);
    final msats = invoice.msats.toInt();

    return Satoshifier.bolt11(
      invoice: input,
      sats: Utils.msatsToSats(msats),
      msats: msats,
      paymentHash: invoice.preimageHash,
      description: Utils.sanitizePaymentLabel(invoice.description),
      expiresAt: invoice.expiresAt.toInt(),
      isTestnet: invoice.network != 'bitcoin',
    );
  }

  static Future<Satoshifier?> tryParse(String data) async {
    try {
      return await parse(data);
    } catch (_) {
      return null;
    }
  }
}
