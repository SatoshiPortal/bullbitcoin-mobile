import 'package:bull_ui/bull_ui.dart';

/// The resolved, ordered rows of a transaction. A caller can insert custom
/// rows for features such as editable labels without the table owning them.
class TransactionDetailsTableView extends StatelessWidget {
  const TransactionDetailsTableView({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => BullDetailsTable(items: rows);
}

class TransactionDetailsRow extends StatelessWidget {
  const TransactionDetailsRow({
    super.key,
    required this.label,
    this.value,
    this.sats,
    this.copyValue,
    this.copiedMessage,
    this.valueWidget,
    this.expansion,
    this.initiallyExpanded = false,
  });

  final String label;
  final String? value;
  final int? sats;
  final String? copyValue;
  final String? copiedMessage;
  final Widget? valueWidget;
  final Widget? expansion;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) => BullDetailsTableItem(
    label: label,
    displayValue: value,
    displayWidget:
        valueWidget ??
        switch (sats) {
          final amount? => BullAmount.signedSats(
            amount,
            interactive: true,
            overrideHideAmounts: true,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
            color: context.bull.onSurface,
            textAlign: TextAlign.end,
          ),
          null => null,
        },
    copyValue: copyValue,
    onCopied: switch (copiedMessage) {
      final message? => () => BullSnackBar.show(context, message: message),
      null => null,
    },
    expandableChild: expansion,
    initiallyExpanded: initiallyExpanded,
  );
}

class TransactionDetailsId extends StatelessWidget {
  const TransactionDetailsId({
    super.key,
    required this.id,
    required this.title,
    required this.copyLabel,
    required this.copiedMessage,
    required this.openUrl,
    this.explorerActions = const [],
  });

  final String id;
  final String title;
  final String copyLabel;
  final String copiedMessage;
  final Future<void> Function(Uri) openUrl;
  final List<
    ({
      String copyLabel,
      String openLabel,
      Future<String?> Function() resolveUrl,
    })
  >
  explorerActions;

  @override
  Widget build(BuildContext context) => BullTransactionViewer(
    id,
    style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
    color: context.bull.onSurface,
    title: title,
    copiedMessage: copiedMessage,
    copyLabel: copyLabel,
    explorerActions: explorerActions,
    openUrl: openUrl,
  );
}

class TransactionDetailsExplanation extends StatelessWidget {
  const TransactionDetailsExplanation({
    super.key,
    this.title,
    this.message,
    this.maxLines,
    this.countdownLabel,
    this.countdownUntil,
  });

  final String? title;
  final String? message;
  final int? maxLines;
  final String? countdownLabel;
  final DateTime? countdownUntil;

  @override
  Widget build(BuildContext context) {
    final bodyStyle = context.bullType.label.copyWith(
      fontWeight: FontWeight.w400,
      color: context.bull.secondary,
    );
    final until = countdownUntil;
    final countdown = countdownLabel;
    final body = message;
    if (title == null && until == null && body != null) {
      return BullText(body, style: bodyStyle, maxLines: maxLines);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title case final heading?) ...[
          Semantics(
            header: true,
            child: BullText(
              heading,
              style: context.bullType.label.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Gap(4),
        ],
        if (body != null) BullText(body, style: bodyStyle, maxLines: maxLines),
        if (until != null && countdown != null) ...[
          if (body != null) const Gap(8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              BullText(countdown, style: bodyStyle),
              const Gap(4),
              BullCountdown(until: until),
            ],
          ),
        ],
      ],
    );
  }
}

class TransactionDetailsFeeBreakdown extends StatelessWidget {
  const TransactionDetailsFeeBreakdown({
    super.key,
    required this.explanation,
    required this.fees,
  });

  final String explanation;
  final List<({String label, int sats})> fees;

  @override
  Widget build(BuildContext context) {
    final style = context.bullType.label.copyWith(fontWeight: FontWeight.w400);
    final color = context.bull.secondary;
    return Column(
      children: [
        const Gap(4),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: BullText(
            explanation,
            style: context.bullType.caption,
            color: color,
          ),
        ),
        for (final fee in fees)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                BullText(fee.label, style: style, color: color),
                const Spacer(),
                BullAmount.signedSats(
                  fee.sats,
                  interactive: true,
                  style: style,
                  color: color,
                ),
              ],
            ),
          ),
        const Gap(4),
      ],
    );
  }
}
