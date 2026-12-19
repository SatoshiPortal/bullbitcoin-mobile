import 'package:bull_ui/bull_ui.dart';

/// No balance can fund the order: says so (prototype `.note`, a red line and
/// no fill) and offers to fund the account. Shared by Buy, Recurring buy and
/// Limit orders.
class ExchangeNoBalance extends StatelessWidget {
  const ExchangeNoBalance({
    super.key,
    required this.title,
    required this.message,
    required this.fundLabel,
    required this.onFund,
  });

  final String title;
  final String message;
  final String fundLabel;
  final VoidCallback onFund;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullNotice(title: title, body: message, tone: BullNoticeTone.error),
      const Gap(BullSpacing.sm),
      BullButton.primary(label: fundLabel, uppercase: true, onPressed: onFund),
    ],
  );
}
