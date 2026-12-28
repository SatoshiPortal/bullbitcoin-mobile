import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/pay/widgets/sinpe_receipt_card.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';

/// Opens the receipt of a SINPE Móvil payment on a page of its own, for the
/// user to show or share.
Future<void> openSinpeReceipt(BuildContext context, FiatPaymentOrder order) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => SinpeReceiptView(order: order),
      ),
    );

class SinpeReceiptView extends StatelessWidget {
  const SinpeReceiptView({super.key, required this.order});

  final FiatPaymentOrder order;

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context).pop();
    return BullPageShell(
      title: context.loc.paySinpeReceipt,
      onAction: close,
      body: SinpeReceiptCard(order: order, sent: order.isPayoutCompleted),
      footer: BullActionStack(
        primary: BullStackAction(label: context.loc.payDone, onPressed: close),
      ),
    );
  }
}
