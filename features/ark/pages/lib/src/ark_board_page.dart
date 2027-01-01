import 'package:bull_ui/bull_ui.dart';

import 'ark_amount_text.dart';
import 'ark_fiat.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;
import 'ark_review_facts.dart';

final class ArkBoardData {
  final bool busy;
  final bool hidden;
  final ArkBoardReviewData? review;

  const ArkBoardData({
    required this.busy,
    required this.hidden,
    required this.review,
  });
}

class ArkBoardPage extends StatelessWidget {
  final ArkBoardData data;
  final VoidCallback onBack;
  final VoidCallback? onConfirm;

  const ArkBoardPage({
    super.key,
    required this.data,
    required this.onBack,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final review = data.review;
    String debit(BigInt sats) => arkSignedSatsText(
      context,
      sats,
      BullAmountSign.debit,
      hidden: data.hidden,
    );
    Widget debitValue(BigInt sats) =>
        arkDebitValue(context, sats, hidden: data.hidden);
    BullFeeLine fee(String label, BigInt sats) => BullFeeLine(
      label: label,
      value: debit(sats),
      valueWidget: debitValue(sats),
    );
    return BullPageShell(
      title: loc.arkBoardToArk,
      onBack: onBack,
      progress: review == null
          ? null
          : Semantics(
              label: data.busy ? loc.arkLoading : null,
              liveRegion: data.busy,
              child: BullFadingLinearProgress(trigger: data.busy),
            ),
      scrollable: review != null,
      body: review == null
          ? BullDetailsSkeleton(loadingLabel: loc.arkLoading, actionCount: 1)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BullAmountHero(
                  amount: data.hidden
                      ? loc.arkHiddenAmount
                      : arkSatsMagnitude(context, review.netSats),
                  unit: loc.arkSatsUnit,
                  sign: data.hidden
                      ? BullAmountSign.none
                      : BullAmountSign.credit,
                  fiat: data.hidden
                      ? null
                      : review.fiat?.text(context, approximate: true),
                ),
                const Gap(BullSpacing.lg),
                BullDetailsTable(
                  framed: false,
                  items: [
                    ArkReviewRow(
                      label: loc.arkFromLabel,
                      value: switch (review.sourceName) {
                        final name? when name.trim().isNotEmpty => name,
                        _ when review.defaultSourceWallet =>
                          loc.arkDefaultBitcoinWalletLabel,
                        _ => loc.arkBoardSourceWallet,
                      },
                    ),
                    ArkReviewRow(label: loc.arkToLabel, value: loc.arkTitle),
                    ArkReviewFeeRow(
                      label: loc.arkTxDetailsFees,
                      value: debit(review.totalFeeSats),
                      valueWidget: data.hidden
                          ? null
                          : debitValue(review.totalFeeSats),
                      total: fee(
                        loc.arkTxDetailsTotalFees,
                        review.totalFeeSats,
                      ),
                      title: loc.arkTxDetailsFeeDetails,
                      lines: [
                        fee(loc.arkNetworkFees, review.minerFeeSats),
                        fee(loc.arkBoardArkFee, review.arkFeeSats),
                      ],
                      explanation: '',
                    ),
                    BullDetailsTableItem(
                      label: loc.arkSendTotalDebited,
                      mutedLabel: true,
                      displayWidget: arkDebitValue(
                        context,
                        review.totalDebitSats,
                        hidden: data.hidden,
                        style: context.bullType.body.copyWith(
                          fontWeight: FontWeight.w500,
                          color: context.bull.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                if (review.failure case final failure? when !data.busy)
                  Semantics(
                    liveRegion: true,
                    child: BullNotice(
                      body: failure,
                      tone: BullNoticeTone.warning,
                      tinted: true,
                    ),
                  ),
              ],
            ),
      footer: review == null
          ? null
          : BullActionStack(
              primary: BullStackAction(
                label: review.retryConfirm && !data.busy
                    ? loc.arkRetry
                    : loc.arkConfirm,
                onPressed: data.busy ? null : onConfirm,
              ),
            ),
    );
  }
}

final class ArkBoardReviewData {
  final BigInt netSats;
  final ArkFiat? fiat;
  final bool retryConfirm;
  final String? failure;
  final String? sourceName;
  final bool defaultSourceWallet;
  final BigInt totalFeeSats;
  final BigInt minerFeeSats;
  final BigInt arkFeeSats;
  final BigInt totalDebitSats;

  const ArkBoardReviewData({
    required this.netSats,
    this.fiat,
    required this.retryConfirm,
    required this.failure,
    this.sourceName,
    this.defaultSourceWallet = false,
    required this.totalFeeSats,
    required this.minerFeeSats,
    required this.arkFeeSats,
    required this.totalDebitSats,
  });
}
