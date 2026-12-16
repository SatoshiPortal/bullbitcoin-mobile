import 'package:flutter/widgets.dart' show BuildContext;
import 'package:primitives/primitives.dart' show BitcoinNetwork;

/// External Bitcoin source that funds a transfer through its own pay flow.
abstract interface class TransferSource {
  String get id;
  String get label;
  BitcoinNetwork get network;
  Future<BigInt?> balanceSat();
  Future<bool> canPay({required BigInt amountSat});
  Future<String?> refundAddress();
  Future<void> synchronize();
  Future<String?> pay(
    BuildContext context, {
    required String address,
    required BigInt amountSat,
  });
}
