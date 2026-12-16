import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/pay/widgets/sinpe_receipt_card.dart';
import 'package:bull_ui/bull_ui.dart'
    show BuildContext, BullBottomSheet, BullSheetContent;

Future<void> showSinpeReceiptBottomSheet(
  BuildContext context,
  FiatPaymentOrder order,
) async {
  await BullBottomSheet.show(
    context: context,
    child: BullSheetContent(
      title: context.loc.paySinpeReceipt,
      body: SinpeReceiptCard(
        order: order,
        sent: order.payoutStatus == OrderPayoutStatus.completed,
      ),
    ),
  );
}
