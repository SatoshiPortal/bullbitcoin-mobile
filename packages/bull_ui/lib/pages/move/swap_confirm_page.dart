import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show AppBar, BackButton, Divider, PreferredSize, Scaffold, Size;

typedef SwapFeeLine = ({String label, String value});
typedef SwapFeeDetails = ({
  String title,
  List<SwapFeeLine> rows,
  SwapFeeLine total,
  List<SwapFeeLine> afterTotal,
  String explanation,
});

typedef SwapConfirmDestination = ({
  String address,
  String copyLabel,
  String shareLabel,
  VoidCallback onShare,
  String explorerLabel,
  VoidCallback? onExplorer,
});

typedef SwapConfirmInternalReview = ({
  String? amount,
  String unit,
  bool amountsHidden,
  String? fiat,
  String qualifier,
  String fromLabel,
  String? debit,
  String toLabel,
  String destination,
  String idLabel,
  String? id,
  String copiedMessage,
  String feesLabel,
  SwapFeeDetails? fees,
  String loadingLabel,
  List<({String title, String body})> warnings,
});

class SwapConfirmPage extends StatelessWidget {
  final String title;
  final String transferLabel;
  final String amount;
  final String? conversion;
  final bool confirming;
  final VoidCallback? onBack;
  final Widget details;
  final ({String title, String message})? error;
  final String actionLabel;
  final VoidCallback? onAction;
  final ({String label, VoidCallback onPressed})? secondary;
  final SwapConfirmInternalReview? internalReview;
  final BullAmountSign reviewSign;
  final SwapConfirmDestination? reviewDestination;
  final List<Widget> reviewExtraRows;

  const SwapConfirmPage({
    super.key,
    required this.title,
    required this.transferLabel,
    required this.amount,
    this.conversion,
    this.confirming = false,
    this.onBack,
    this.details = const SizedBox.shrink(),
    this.error,
    required this.actionLabel,
    this.onAction,
    this.secondary,
    this.internalReview,
    this.reviewSign = BullAmountSign.credit,
    this.reviewDestination,
    this.reviewExtraRows = const [],
  });

  @override
  Widget build(BuildContext context) {
    if (internalReview case final review?) {
      return _buildInternal(context, review);
    }
    return _buildLegacy(context);
  }

  Widget _buildInternal(
    BuildContext context,
    SwapConfirmInternalReview review,
  ) {
    if (confirming && onAction == null && secondary == null) {
      return BullPageShell(
        title: title,
        onBack: onBack,
        scrollable: false,
        body: BullDetailsSkeleton(
          loadingLabel: review.loadingLabel,
          actionCount: 1,
        ),
      );
    }

    final id = review.id;
    final fees = review.fees;
    return BullPageShell(
      title: title,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          const Gap(BullSpacing.lg),
          if (review.amount case final amount?)
            BullAmountHero(
              amount: amount,
              unit: review.unit,
              sign: review.amountsHidden ? BullAmountSign.none : reviewSign,
              fiat: review.fiat,
              status: review.qualifier,
            )
          else
            const Center(child: BullShimmerLine(width: 160, height: 40)),
          if (conversion case final text? when !review.amountsHidden)
            Padding(
              padding: const EdgeInsets.only(top: BullSpacing.xs),
              child: Text(
                text,
                style: context.bullType.body.copyWith(
                  color: context.bull.textMuted,
                ),
              ),
            ),
          const Gap(BullSpacing.lg),
          BullDetailsTable(
            framed: false,
            items: [
              _reviewRow(context, review.fromLabel, review.debit, wide: true),
              if (reviewDestination case final destination?)
                BullDetailsTableItem(
                  label: review.toLabel,
                  mutedLabel: true,
                  displayWidget: _destinationLink(context, review, destination),
                )
              else
                _reviewRow(context, review.toLabel, review.destination),
              if (id != null)
                BullDetailsTableItem(
                  label: review.idLabel,
                  mutedLabel: true,
                  displayWidget: BullCopyValue(
                    value: id,
                    text: bullShortIdentifier(id),
                    semanticsLabel:
                        '${review.idLabel}: ${bullShortIdentifier(id)}',
                    textAlign: .end,
                    copiedMessage: review.copiedMessage,
                  ),
                ),
              ...reviewExtraRows,
              if (fees != null)
                BullDetailsTableItem(
                  label: review.feesLabel,
                  mutedLabel: true,
                  displayWidget: BullTextLink(
                    text: fees.total.value,
                    semanticsLabel: '${review.feesLabel}: ${fees.total.value}',
                    textAlign: .end,
                    onTap: () => BullBottomSheet.show<void>(
                      context: context,
                      child: BullFeeSheet(
                        title: fees.title,
                        rows: [for (final row in fees.rows) _feeLine(row)],
                        total: _feeLine(fees.total),
                        afterTotal: [
                          for (final row in fees.afterTotal) _feeLine(row),
                        ],
                        explanation: fees.explanation,
                      ),
                    ),
                  ),
                )
              else
                _reviewRow(context, review.feesLabel, null),
            ],
          ),
          Divider(height: BullSizes.borderHairline, color: context.bull.border),
          for (final warning in review.warnings) ...[
            const Gap(BullSpacing.md),
            BullNotice(
              title: warning.title,
              body: warning.body,
              tone: BullNoticeTone.warning,
              tinted: true,
            ),
          ],
          if (error case final error?) ...[
            const Gap(BullSpacing.md),
            BullNotice(
              title: error.title,
              body: error.message,
              tone: BullNoticeTone.error,
              tinted: true,
            ),
          ],
          const Gap(BullSpacing.lg),
        ],
      ),
      footer: BullActionStack(
        primary: BullStackAction(label: actionLabel, onPressed: onAction),
        secondary: [
          if (secondary case final action?)
            BullStackAction(label: action.label, onPressed: action.onPressed),
        ],
      ),
    );
  }

  Widget _destinationLink(
    BuildContext context,
    SwapConfirmInternalReview review,
    SwapConfirmDestination destination,
  ) {
    final short = bullShortIdentifier(destination.address);
    return BullTextLink(
      text: short,
      textAlign: .end,
      semanticsLabel: '${review.toLabel}: $short',
      onTap: () => BullIdentifierSheet.show(
        context,
        title: review.toLabel,
        value: destination.address,
        copyLabel: destination.copyLabel,
        copiedMessage: review.copiedMessage,
        shareLabel: destination.shareLabel,
        onShare: destination.onShare,
        explorerLabel: destination.onExplorer == null
            ? null
            : destination.explorerLabel,
        onExplorer: destination.onExplorer,
      ),
    );
  }

  BullFeeLine _feeLine(SwapFeeLine line) =>
      BullFeeLine(label: line.label, value: line.value);

  Widget _reviewRow(
    BuildContext context,
    String label,
    String? value, {
    bool wide = false,
  }) => BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    wideLabel: wide,
    displayWidget: value == null
        ? const BullShimmerLine()
        : Text(
            value,
            textAlign: .end,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w600),
          ),
  );

  Widget _buildLegacy(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          height: 3,
          trigger: confirming,
          backgroundColor: context.appColors.onPrimary,
          foregroundColor: context.appColors.primary,
        ),
      ),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              const Gap(8),
              Text(
                transferLabel,
                textAlign: .center,
                style: context.bullType.body.copyWith(
                  color: context.appColors.textMuted,
                ),
              ),
              const Gap(4),
              BullText(
                amount,
                textAlign: .center,
                style: context.bullType.headline,
                color: context.appColors.text,
              ),
              if (conversion case final conversion?)
                Text(
                  conversion,
                  style: context.bullType.label.copyWith(
                    color: context.appColors.textMuted,
                  ),
                  textAlign: .center,
                ),
              const Gap(40),
              details,
              const Gap(24),
              if (error case final error?)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      BullText(
                        error.title,
                        style: context.bullType.body.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                        color: context.appColors.error,
                        maxLines: 5,
                        textAlign: .center,
                      ),
                      const Gap(8),
                      BullText(
                        error.message,
                        style: context.bullType.body,
                        color: context.appColors.error,
                        maxLines: 5,
                        textAlign: .center,
                      ),
                      const Gap(8),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            BullButton.primary(label: actionLabel, onPressed: onAction),
            if (secondary case final secondary?) ...[
              const Gap(8),
              BullButton.secondary(
                label: secondary.label,
                onPressed: secondary.onPressed,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
