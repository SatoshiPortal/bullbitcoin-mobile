import 'package:bull_ark/bull_ark.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';

/// Ark, able to pay one invoice.
typedef SendArkSource = ({
  ArkAccountId account,
  String invoice,
  BigInt balanceSat,

  /// The user receives Lightning in Ark, so Ark also pays it unless they pick another wallet.
  bool isLightningDefault,
});

/// Offers Ark for a Lightning invoice its balance covers. What Ark last saw is enough to offer it: Ark prices the payment itself before it can be confirmed.
final class FindArkInvoiceSourceUsecase {
  final ArkTransferFacade? _ark;
  const FindArkInvoiceSourceUsecase(this._ark);

  Future<SendArkSource?> execute(Bolt11PaymentRequest request) async {
    final ark = _ark;
    if (ark == null || request.amountSat <= 0) return null;
    switch (await ark.load()) {
      case Err():
        return null;
      case Ok(value: final context):
        final account = context.config.id;
        final balance = context.snapshot.spendable?.value;
        return balance == null ||
                balance < BigInt.from(request.amountSat) ||
                account.network.isMainnet == request.isTestnet
            ? null
            : (
                account: account,
                invoice: request.invoice,
                balanceSat: balance,
                isLightningDefault: context.isLightningDefault,
              );
    }
  }
}
