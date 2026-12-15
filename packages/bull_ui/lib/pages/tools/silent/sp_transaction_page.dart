import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpTransactionPage extends StatelessWidget {
  final String title;
  final bool isIncoming;
  final String status;
  final bool isVerificationFailed;
  final String amount;
  final String? unit;
  final String? fiat;
  final List<Widget> topRows;
  final List<Widget> rows;
  final String? statusLabel;
  final String transactionIdLabel;
  final Widget transactionId;
  final VoidCallback onClose;
  final VoidCallback? onOpenValidation;
  final VoidCallback? onShare;
  final String? shareLabel;
  final bool hideSign;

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
    this.topRows = const [],
    this.statusLabel,
    this.unit,
    this.fiat,
    this.onShare,
    this.shareLabel,
    this.hideSign = false,
  });

  @override
  Widget build(BuildContext context) {
    final tone = isVerificationFailed
        ? BullStatusTone.error
        : onOpenValidation != null
        ? BullStatusTone.warning
        : BullStatusTone.neutral;
    final validation = onOpenValidation;
    final statusValue = validation == null
        ? Text(
            status,
            style: context.bullType.body.copyWith(
              color: tone.textColor(context),
            ),
          )
        : BullTextLink(
            text: status,
            onTap: validation,
            tone: tone,
            textAlign: TextAlign.end,
          );
    return BullPageShell(
      title: title,
      onBack: onShare == null ? null : onClose,
      onAction: onShare ?? onClose,
      actionIcon: onShare == null ? null : Icons.ios_share,
      actionTooltip: onShare == null ? null : shareLabel,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullAmountHero(
            amount: amount,
            unit: unit,
            fiat: fiat,
            sign: hideSign
                ? BullAmountSign.none
                : isIncoming
                ? BullAmountSign.credit
                : BullAmountSign.debit,
          ),
          const Gap(BullSpacing.lg),
          BullDetailsTable(
            framed: false,
            items: [
              ...topRows,
              BullDetailsTableItem(
                label: transactionIdLabel,
                displayWidget: transactionId,
                mutedLabel: true,
                singleLineLabel: true,
              ),
              if (statusLabel case final label?)
                BullDetailsTableItem(
                  label: label,
                  displayWidget: statusValue,
                  mutedLabel: true,
                  singleLineLabel: true,
                )
              else
                statusValue,
              ...rows,
            ],
          ),
        ],
      ),
    );
  }
}
