import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount;
import 'package:material_ui/material_ui.dart'
    show
        AppBar,
        BackButton,
        Divider,
        MaterialLocalizations,
        PreferredSize,
        Scaffold,
        Size;

import '../generated/l10n/swap_localizations.dart';

enum SwapConfirmAction { confirm, continueToDetails, retry }

enum SwapFeeLineKind {
  lockupNetworkFee,
  receiveNetworkFee,
  refundNetworkFee,
  serverNetworkFees,
  transferFee,
  quoteAdjustment,
  amountToSend,
  totalToSend,
  receiveAmount,
  amountToReceive,
}

/// One fee line in sats; the page formats it and chooses the sign.
typedef SwapFeeItem = ({SwapFeeLineKind kind, int sats});

/// [transferFeePercent] is the swap provider's rate in percent units (0.25 is
/// 0.25%), named on the transfer fee line; null when the swap carries no rate.
typedef SwapFeeBreakdown = ({
  List<SwapFeeItem> rows,
  int? totalSats,
  List<SwapFeeItem> afterTotal,
  double? transferFeePercent,
});

typedef SwapConfirmDestination = ({
  String address,
  VoidCallback onShare,
  VoidCallback? onExplorer,
});

typedef SwapConfirmInternalReview = ({
  int? amountSats,
  BitcoinUnit unit,
  ({String currency, double rate})? fiat,
  String? fromWalletName,
  int? debitSats,
  String? destinationWalletName,
  String? id,
  SwapFeeBreakdown? fees,
  List<({String title, String body})> warnings,
});

class SwapConfirmPage extends StatelessWidget {
  final bool external;
  final String amount;
  final String? conversion;
  final bool confirming;
  final VoidCallback? onBack;
  final Widget details;
  final ({String title, String message})? error;
  final SwapConfirmAction action;
  final VoidCallback? onAction;
  final VoidCallback? onSecondaryContinue;
  final SwapConfirmInternalReview? internalReview;
  final SwapConfirmDestination? reviewDestination;
  final List<Widget> reviewExtraRows;

  const SwapConfirmPage({
    super.key,
    required this.external,
    required this.amount,
    this.conversion,
    this.confirming = false,
    this.onBack,
    this.details = const SizedBox.shrink(),
    this.error,
    this.action = SwapConfirmAction.confirm,
    this.onAction,
    this.onSecondaryContinue,
    this.internalReview,
    this.reviewDestination,
    this.reviewExtraRows = const [],
  });

  String _actionLabel(SwapLocalizations copy) => switch (action) {
    SwapConfirmAction.confirm => copy.coreScreensConfirmButton,
    SwapConfirmAction.continueToDetails => copy.swapContinueButton,
    SwapConfirmAction.retry => copy.retry,
  };

  String _feeLabel(
    SwapLocalizations copy,
    SwapFeeLineKind kind,
    String? transferFeeRate,
  ) => switch (kind) {
    SwapFeeLineKind.lockupNetworkFee => copy.txDetailsLockupNetworkFee,
    SwapFeeLineKind.receiveNetworkFee => copy.transactionLabelReceiveNetworkFee,
    SwapFeeLineKind.refundNetworkFee => copy.txDetailsRefundNetworkFee,
    SwapFeeLineKind.serverNetworkFees => copy.transactionLabelServerNetworkFees,
    SwapFeeLineKind.transferFee => switch (transferFeeRate) {
      final rate? => copy.transactionDetailLabelTransferFeeWithRate(rate),
      null => copy.transactionDetailLabelTransferFee,
    },
    SwapFeeLineKind.quoteAdjustment => copy.swapReviewQuoteAdjustment,
    SwapFeeLineKind.amountToSend => copy.swapReviewAmountToSend,
    SwapFeeLineKind.totalToSend => copy.swapReviewTotalToSend,
    SwapFeeLineKind.receiveAmount => copy.coreScreensReceiveAmountLabel,
    SwapFeeLineKind.amountToReceive => copy.swapReviewAmountToReceive,
  };

  @override
  Widget build(BuildContext context) {
    final copy = SwapLocalizations.of(context);
    if (internalReview case final review?) {
      return _buildInternal(context, copy, review);
    }
    return _buildLegacy(context, copy);
  }

  Widget _buildInternal(
    BuildContext context,
    SwapLocalizations copy,
    SwapConfirmInternalReview review,
  ) {
    if (confirming && onAction == null && onSecondaryContinue == null) {
      return BullPageShell(
        title: copy.swapConfirmTransferTitle,
        onBack: onBack,
        scrollable: false,
        body: BullDetailsSkeleton(
          loadingLabel: copy.txDetailsLoading,
          actionCount: 1,
        ),
      );
    }

    final id = review.id;
    final fees = review.fees;
    // Amounts follow the app-wide hide setting, as the review always did.
    final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
    final hidden =
        snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
    final locale = bullDateLocale(context);
    String sats(int value, BullAmountSign sign) {
      final amount = hidden
          ? BullUiLocalizations.of(context).amountHidden
          : bullSignedAmount(
              bullSatsMagnitude(value.abs(), .sats, locale),
              sign,
            );
      return '$amount ${BitcoinUnit.sats.code}';
    }

    String signed(int value) =>
        sats(value, value < 0 ? BullAmountSign.credit : BullAmountSign.debit);
    String? totalText(int? value) => value == null ? null : signed(value);
    BullAmountSign afterSign(SwapFeeItem row) => switch (row.kind) {
      SwapFeeLineKind.receiveAmount => BullAmountSign.none,
      SwapFeeLineKind.amountToReceive => BullAmountSign.credit,
      SwapFeeLineKind.amountToSend when row.sats < 0 => BullAmountSign.credit,
      _ => BullAmountSign.debit,
    };
    Widget satsValue(int value, BullAmountSign sign, {TextStyle? style}) =>
        hidden
        ? Text(sats(value, sign), style: style, textAlign: TextAlign.end)
        : BullAmountText(
            amount: bullSignedAmount(
              bullSatsMagnitude(value.abs(), .sats, locale),
              sign,
            ),
            unit: BitcoinUnit.sats.code,
            style: style,
            textAlign: TextAlign.end,
            semanticsLabel: sats(value, sign),
          );
    Widget signedValue(int value) => satsValue(
      value,
      value < 0 ? BullAmountSign.credit : BullAmountSign.debit,
    );
    final totalFees = totalText(fees?.totalSats);
    String? fiat(int value) => switch (review.fiat) {
      (:final currency, :final rate) when currency.isNotEmpty =>
        FormatAmount.reviewFiat(
          value.abs(),
          currency,
          rate: rate,
          showAmount: !hidden,
        ),
      _ => null,
    };
    Widget? fiatValue(int value) => switch (review.fiat) {
      (:final currency, :final rate) when currency.isNotEmpty && !hidden =>
        BullAmountText(
          amount: FormatAmount.fiatMagnitude(
            ConvertAmount.satsToFiat(value.abs(), rate),
            currencyCode: currency,
          ),
          unit: currency,
          textAlign: TextAlign.end,
        ),
      _ => null,
    };
    final totalFeesFiat = switch (fees?.totalSats) {
      final total? => fiat(total),
      null => null,
    };
    final transferFeeRate = FormatAmount.percent(
      fees?.transferFeePercent,
      locale: locale,
    );
    final fromLabel = switch (review.fromWalletName) {
      final name? => copy.txDetailsFromWallet(name),
      null => copy.coreScreensFromLabel,
    };
    final toLabel = copy.coreScreensToLabel;
    final destinationName =
        review.destinationWalletName ?? copy.swapRescueAmountUnknown;
    final idLabel = copy.swapRescueTransferId;
    final feesLabel = copy.swapConfirmFees;
    final qualifier = external
        ? copy.coreScreensExternalTransfer
        : copy.swapReviewAmountToReceive;
    final reviewSign = external ? BullAmountSign.debit : BullAmountSign.credit;

    return BullPageShell(
      title: copy.swapConfirmTransferTitle,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          const Gap(BullSpacing.lg),
          if (review.amountSats case final amountSats?)
            BullAmountHero(
              amount: hidden
                  ? BullUiLocalizations.of(context).amountHidden
                  : bullSatsMagnitude(amountSats, review.unit, locale),
              unit: review.unit.code.toUpperCase(),
              sign: hidden ? BullAmountSign.none : reviewSign,
              fiat: fiat(amountSats),
              status: qualifier,
            )
          else
            const Center(child: BullShimmerLine(width: 160, height: 40)),
          if (conversion case final text? when !hidden)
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
              BullDetailsTableItem(
                label: fromLabel,
                mutedLabel: true,
                wideLabel: true,
                displayWidget: switch (review.debitSats) {
                  final debit? => satsValue(
                    debit,
                    BullAmountSign.debit,
                    style: context.bullType.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  null => const BullShimmerLine(),
                },
              ),
              if (reviewDestination case final destination?)
                BullDetailsTableItem(
                  label: toLabel,
                  mutedLabel: true,
                  displayWidget: _destinationLink(
                    context,
                    copy,
                    toLabel,
                    destination,
                  ),
                )
              else
                _reviewRow(context, toLabel, destinationName),
              if (id != null)
                BullDetailsTableItem(
                  label: idLabel,
                  mutedLabel: true,
                  displayWidget: BullCopyValue(
                    value: id,
                    copyLabel: MaterialLocalizations.of(context)
                        .copyButtonLabel,
                    semanticsLabel: idLabel,
                    textAlign: .end,
                    copiedMessage: copy.copiedToClipboard,
                  ),
                ),
              ...reviewExtraRows,
              if (fees != null)
                BullDetailsTableItem(
                  label: feesLabel,
                  mutedLabel: true,
                  displayWidget: BullTextLink(
                    text: totalFees ?? copy.swapRescueAmountUnknown,
                    textWidget: switch (fees.totalSats) {
                      final value? when !hidden => signedValue(value),
                      _ => null,
                    },
                    semanticsLabel:
                        '$feesLabel: ${totalFees ?? copy.swapRescueAmountUnknown}',
                    textAlign: .end,
                    onTap: () => BullBottomSheet.show<void>(
                      context: context,
                      child: BullFeeSheet(
                        title: copy.txDetailsFeeDetails,
                        rows: [
                          for (final row in fees.rows)
                            _feeLine(
                              copy,
                              row,
                              signed(row.sats),
                              signedValue(row.sats),
                              fiat(row.sats),
                              fiatValue(row.sats),
                              transferFeeRate,
                            ),
                        ],
                        total: BullFeeLine(
                          label: copy.txDetailsTotalFees,
                          value: totalFees ?? copy.swapRescueAmountUnknown,
                          valueWidget: switch (fees.totalSats) {
                            final value? => signedValue(value),
                            null => Text(copy.swapRescueAmountUnknown),
                          },
                          detail: totalFeesFiat,
                          detailWidget: switch (fees.totalSats) {
                            final value? => fiatValue(value),
                            null => null,
                          },
                        ),
                        afterTotal: [
                          for (final row in fees.afterTotal)
                            _feeLine(
                              copy,
                              row,
                              sats(row.sats, afterSign(row)),
                              satsValue(row.sats, afterSign(row)),
                              fiat(row.sats),
                              fiatValue(row.sats),
                              transferFeeRate,
                            ),
                        ],
                        explanation: copy.txDetailsFeeExplanation,
                      ),
                    ),
                  ),
                )
              else
                _reviewRow(context, feesLabel, null),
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
        primary: BullStackAction(
          label: _actionLabel(copy),
          onPressed: onAction,
        ),
        secondary: [
          if (onSecondaryContinue case final onSecondary?)
            BullStackAction(
              label: copy.swapContinueButton,
              onPressed: onSecondary,
            ),
        ],
      ),
    );
  }

  Widget _destinationLink(
    BuildContext context,
    SwapLocalizations copy,
    String toLabel,
    SwapConfirmDestination destination,
  ) {
    return BullValueLink(
      value: destination.address,
      textAlign: .end,
      semanticsLabel: toLabel,
      copiedMessage: copy.copiedToClipboard,
      copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
      actions: [
        if (destination.onExplorer case final action?)
          BullValueAction(
            label: copy.swapReviewViewInExplorer,
            onPressed: action,
          ),
        BullValueAction(
          label: copy.swapReviewShare,
          onPressed: destination.onShare,
        ),
      ],
    );
  }

  BullFeeLine _feeLine(
    SwapLocalizations copy,
    SwapFeeItem line,
    String label,
    Widget value,
    String? fiat,
    Widget? fiatValue,
    String? transferFeeRate,
  ) => BullFeeLine(
    label: _feeLabel(copy, line.kind, transferFeeRate),
    value: label,
    valueWidget: value,
    detail: fiat,
    detailWidget: fiatValue,
  );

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

  Widget _buildLegacy(BuildContext context, SwapLocalizations copy) => Scaffold(
    appBar: AppBar(
      title: Text(copy.swapConfirmTransferTitle),
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(trigger: confirming),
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
                external
                    ? copy.coreScreensExternalTransfer
                    : copy.coreScreensInternalTransfer,
                textAlign: .center,
                style: context.bullType.body.copyWith(
                  color: context.bull.textMuted,
                ),
              ),
              const Gap(4),
              BullText(
                amount,
                textAlign: .center,
                style: context.bullType.headline,
                color: context.bull.text,
              ),
              if (conversion case final conversion?)
                Text(
                  conversion,
                  style: context.bullType.label.copyWith(
                    color: context.bull.textMuted,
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
                        color: context.bull.error,
                        maxLines: 5,
                        textAlign: .center,
                      ),
                      const Gap(8),
                      BullText(
                        error.message,
                        style: context.bullType.body,
                        color: context.bull.error,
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
            BullButton.primary(label: _actionLabel(copy), onPressed: onAction),
            if (onSecondaryContinue case final onSecondary?) ...[
              const Gap(8),
              BullButton.secondary(
                label: copy.swapContinueButton,
                onPressed: onSecondary,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
