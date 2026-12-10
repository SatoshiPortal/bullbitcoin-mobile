import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpTransactionPage extends StatelessWidget {
  final String title;
  final bool isIncoming;
  final String status;
  final bool isVerificationFailed;
  final String amount;
  final List<BullDetailsTableItem> rows;
  final String transactionIdLabel;
  final Widget transactionId;
  final VoidCallback onClose;
  final VoidCallback? onOpenValidation;

  const SpTransactionPage({
    super.key,
    required this.title,
    required this.isIncoming,
    required this.status,
    required this.isVerificationFailed,
    required this.amount,
    required this.rows,
    required this.transactionIdLabel,
    required this.transactionId,
    required this.onClose,
    this.onOpenValidation,
  });

  @override
  Widget build(BuildContext context) {
    final label = Text(
      status,
      style: context.bullType.body
          .copyWith(fontWeight: FontWeight.w500)
          .copyWith(
            color: isVerificationFailed ? context.bull.error : null,
            decoration: onOpenValidation == null
                ? null
                : TextDecoration.underline,
          ),
    );
    return BullTransactionDetailsPage(
      title: title,
      isLoading: false,
      isIncoming: isIncoming,
      onClose: onClose,
      status: onOpenValidation == null
          ? label
          : InkWell(onTap: onOpenValidation, child: label),
      amount: Text(
        amount,
        style: context.bullType.headline.copyWith(
          color: context.bull.secondary,
          fontWeight: .w500,
        ),
      ),
      details: Column(
        children: [
          BullDetailsTable(items: rows),
          const Gap(16),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              transactionIdLabel,
              style: context.bullType.body.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ),
          const Gap(4),
          Align(alignment: Alignment.centerLeft, child: transactionId),
        ],
      ),
    );
  }
}
