import 'package:primitives/primitives.dart' show Err, Ok;
import 'package:satoshifier/satoshifier.dart';
import 'package:sync/sync.dart' show canonicalBitcoinPsbt;

class PsbtParser {
  static Future<Satoshifier> parse(String psbtBase64) async =>
      switch (canonicalBitcoinPsbt(psbtBase64)) {
        Ok(:final value) => Satoshifier.psbt(psbt: value),
        Err() => throw 'Invalid PSBT',
      };

  static Future<Satoshifier?> tryParse(String psbtBase64) async {
    try {
      return await parse(psbtBase64);
    } catch (_) {
      return null;
    }
  }
}
