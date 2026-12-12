import 'package:primitives/primitives.dart' show BitcoinNetwork;

/// A receive-only transfer target outside the wallet inventory.
abstract interface class TransferDestination {
  String get id;
  String get label;
  BitcoinNetwork get network;
  Future<BigInt?> balanceSat();
  Future<String?> nextReceiveAddress();
  Future<void> synchronize();
}
