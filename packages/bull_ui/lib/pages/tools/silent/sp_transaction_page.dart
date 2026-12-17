import 'package:bull_ui/bull_ui.dart';

class SpTransactionTextRow extends StatelessWidget {
  final String label;
  final String value;
  final bool singleLineLabel;

  const SpTransactionTextRow({
    super.key,
    required this.label,
    required this.value,
    this.singleLineLabel = false,
  });

  @override
  Widget build(BuildContext context) => BullDetailsTableItem(
    label: label,
    displayValue: value,
    mutedLabel: true,
    singleLineLabel: singleLineLabel,
  );
}

class SpTransactionIdentifier extends StatelessWidget {
  final String title;
  final String value;
  final String copyLabel;
  final String copiedMessage;
  final String? explorerLabel;
  final VoidCallback? onExplorer;
  final String? shareLabel;
  final VoidCallback? onShare;

  const SpTransactionIdentifier({
    super.key,
    required this.title,
    required this.value,
    required this.copyLabel,
    required this.copiedMessage,
    this.explorerLabel,
    this.onExplorer,
    this.shareLabel,
    this.onShare,
  });

  @override
  Widget build(BuildContext context) => BullTextLink(
    text: bullShortIdentifier(value),
    textAlign: TextAlign.end,
    onTap: () => BullBottomSheet.show<void>(
      context: context,
      child: BullIdentifierSheet(
        title: title,
        value: value,
        copyLabel: copyLabel,
        copiedMessage: copiedMessage,
        splitTransactionId: true,
        explorerLabel: explorerLabel,
        onExplorer: onExplorer,
        shareLabel: shareLabel,
        onShare: onShare,
      ),
    ),
  );
}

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

  /// Uses a back chevron instead of a close icon for the same exit action.
  final bool showBackButton;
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
    this.showBackButton = false,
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
      onBack: showBackButton ? onClose : null,
      onAction: showBackButton ? null : onClose,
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
