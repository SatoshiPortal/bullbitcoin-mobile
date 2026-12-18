import 'package:bull_ui/bull_ui.dart';

BullAmountHero sendReviewHero({
  required String amount,
  required String unit,
  required bool hidden,
  required String? fiat,
  required String? unitTooltip,
  required VoidCallback? onUnitTap,
}) => BullAmountHero(
  amount: amount,
  unit: unit,
  sign: hidden ? BullAmountSign.none : BullAmountSign.debit,
  fiat: fiat,
  unitTooltip: unitTooltip,
  onUnitTap: onUnitTap,
);

Widget sendReviewAction(String label, VoidCallback? onPressed) =>
    BullActionStack(
      primary: BullStackAction(label: label, onPressed: onPressed),
    );

Future<void> showPaymentReviewIdentifier(
  BuildContext context, {
  required String title,
  required String value,
  required String copyLabel,
  required String copiedMessage,
  required String? shareLabel,
  required VoidCallback? onShare,
  required String? explorerLabel,
  required VoidCallback? onExplorer,
}) => BullIdentifierSheet.show(
  context,
  title: title,
  value: value,
  copyLabel: copyLabel,
  copiedMessage: copiedMessage,
  shareLabel: shareLabel,
  onShare: onShare,
  explorerLabel: explorerLabel,
  onExplorer: onExplorer,
);

/// [emphasized] marks a total: bold label and bold value.
Widget sendReviewRow(
  String label,
  Widget value, {
  String? detail,
  bool emphasized = false,
}) => BullDetailsTableItem(
  label: label,
  mutedLabel: true,
  emphasized: emphasized,
  displayWidget: detail == null
      ? value
      : Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            value,
            Text(detail, textAlign: .end),
          ],
        ),
);

Widget sendReviewText(
  String label,
  String? value, {
  String? detail,
  bool emphasized = false,
}) => sendReviewRow(
  label,
  value == null
      ? const BullShimmerLine()
      : Text(
          value,
          textAlign: .end,
          style: emphasized
              ? const TextStyle(fontWeight: FontWeight.w700)
              : null,
        ),
  detail: value == null ? null : detail,
  emphasized: emphasized,
);

Widget sendReviewLink(String text, String semanticsLabel, VoidCallback onTap) =>
    BullTextLink(
      text: text,
      semanticsLabel: semanticsLabel,
      textAlign: .end,
      onTap: onTap,
    );

BullFeeSheet sendReviewFeeSheet({
  required String title,
  required List<({String label, String value})> rows,
  required ({String label, String value}) total,
  required String explanation,
  String? closeLabel,
}) => BullFeeSheet(
  title: title,
  rows: [
    for (final row in rows) BullFeeLine(label: row.label, value: row.value),
  ],
  total: BullFeeLine(label: total.label, value: total.value),
  explanation: explanation,
  closeLabel: closeLabel,
);

Widget sendReviewFeeRow(
  BuildContext context, {
  required String label,
  required BullFeeSheet? sheet,
  String? detail,
  bool approximate = false,
  String? unavailable,
}) {
  if (sheet == null) return sendReviewText(label, unavailable);
  final text = approximate ? '≈ ${sheet.total.value}' : sheet.total.value;
  return sendReviewRow(
    label,
    sendReviewLink(
      text,
      '$label: $text',
      () => BullBottomSheet.show<void>(context: context, child: sheet),
    ),
    detail: detail,
  );
}

/// Payment review chrome shared by Send and the atlas. The caller resolves the
/// facts, current action (including external signing), and recovery messages.
class PaymentReviewPage extends StatelessWidget {
  final String title;
  final BullAmountHero? hero;
  final String? enteredDetail;
  final List<Widget> facts;
  final Widget? error;
  final Widget? warning;
  final String? loadingLabel;
  final String? workingLabel;
  final VoidCallback onBack;
  final Widget footer;

  const PaymentReviewPage({
    super.key,
    required this.title,
    required this.facts,
    required this.onBack,
    required this.footer,
    this.hero,
    this.enteredDetail,
    this.error,
    this.warning,
    this.loadingLabel,
    this.workingLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (loadingLabel case final label? when error == null) {
      return BullPageShell(
        title: title,
        onBack: onBack,
        scrollable: false,
        body: BullDetailsSkeleton(loadingLabel: label, actionCount: 1),
      );
    }
    return BullPageShell(
      title: title,
      onBack: onBack,
      progress: switch (workingLabel) {
        final label? => Semantics(
          label: label,
          liveRegion: true,
          child: const BullShimmerLine(
            height: BullSpacing.xxs,
            padding: EdgeInsets.zero,
          ),
        ),
        null => null,
      },
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // No step bar: the review follows the prototype (`#s-review`).
          const Gap(BullSpacing.md),
          ?hero,
          if (enteredDetail case final detail?) ...[
            const Gap(BullSpacing.xs),
            Text(
              detail,
              style: context.bullType.body.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ],
          const Gap(BullSpacing.lg),
          BullDetailsTable(framed: false, items: facts),
          if (warning case final message?) ...[
            // Attached to the total it is about.
            const Gap(BullSpacing.xs),
            message,
          ],
          if (error case final message?) ...[
            const Gap(BullSpacing.md),
            Semantics(liveRegion: true, child: message),
          ],
          const Gap(BullSpacing.lg),
        ],
      ),
      footer: footer,
    );
  }
}
