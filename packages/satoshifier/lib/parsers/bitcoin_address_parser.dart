import 'package:primitives/primitives.dart' show BitcoinNetwork, Ok;
import 'package:satoshifier/satoshifier.dart';
import 'package:sync/sync.dart' show parseBitcoinAddress;

class BitcoinAddressParser {
  static Future<Satoshifier> parse(String data) async {
    // Classify from the address encoding, then validate against that one
    // network, so the answer never depends on the order networks are tried in.
    final network = Network.fromBitcoinAddress(data);
    if (network?.toPrimitives case final BitcoinNetwork chain) {
      if (parseBitcoinAddress(data, chain) case Ok(:final value)) {
        return Satoshifier.bitcoinAddress(address: value, network: network!);
      }
    }
    throw 'Invalid bitcoin address';
  }

  static Future<Satoshifier?> tryParse(String data) async {
    try {
      return await parse(data);
    } catch (_) {
      return null;
    }
  }
}
