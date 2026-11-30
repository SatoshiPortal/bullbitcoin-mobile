import 'package:primitives/primitives.dart';

/// An address outside the user's wallets that a transfer pays to.
final class TransferExternalDestination {
  final String address;
  final Network network;

  const TransferExternalDestination({
    required this.address,
    required this.network,
  });

  bool get isLiquid => network is LiquidNetwork;
}
