import 'package:primitives/primitives.dart' show decodeBech32m;
import 'package:satoshifier/satoshifier.dart';

/// Ark addresses share one prefix across protocols that cannot pay each other.
/// The first character after `ark1` tells them apart.
class ArkAddressParser {
  static Future<Satoshifier> parse(String data) async {
    if (data.length <= 4096) {
      if (decodeBech32m(data) case (
        final prefix && ('ark' || 'tark'),
        [final version, ...final payload],
      )) {
        final protocol = switch (version) {
          // A version byte and two 32-byte keys: 65 bytes in 104 characters.
          0 when payload.length == 103 => ArkProtocol.arkade,
          1 when payload.isNotEmpty => ArkProtocol.bark,
          _ => throw 'Unknown Ark address',
        };
        return Satoshifier.arkAddress(
          address: data.toLowerCase(),
          protocol: protocol,
          isTestnet: prefix == 'tark',
        );
      }
    }
    throw 'Invalid Ark address';
  }

  static Future<Satoshifier?> tryParse(String data) async {
    try {
      return await parse(data);
    } catch (_) {
      return null;
    }
  }
}
