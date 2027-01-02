import 'package:primitives/primitives.dart' show Err, Ok;
import 'package:satoshifier/satoshifier.dart';
import 'package:sync/sync.dart' show liquidAddressNetwork;

class LiquidAddressParser {
  static Future<Satoshifier> parse(String data) async {
    final address = Utils.isUppercaseAlphanumeric(data)
        ? data.toLowerCase()
        : data;

    return switch (await liquidAddressNetwork(address)) {
      Ok(:final value) => Satoshifier.liquidAddress(
        address: address,
        network: Network.fromLiquidNetwork(value),
      ),
      Err() => throw 'Invalid liquid address',
    };
  }

  static Future<Satoshifier?> tryParse(String data) async {
    try {
      return await parse(data);
    } catch (_) {
      return null;
    }
  }
}
