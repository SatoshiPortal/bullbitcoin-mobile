import 'package:bull_ui/bull_ui.dart';

final class ArkBoardData {
  final String title;
  final String loadingLabel;
  final bool busy;
  final bool hidden;
  final ArkBoardReviewData? review;

  const ArkBoardData({
    required this.title,
    required this.loadingLabel,
    required this.busy,
    this.hidden = false,
    required this.review,
  });
}

class ArkBoardPage extends StatelessWidget {
  final ArkBoardData data;
  final List<Widget> facts;
  final VoidCallback onBack;
  final VoidCallback? onConfirm;

  const ArkBoardPage({
    super.key,
    required this.data,
    required this.facts,
    required this.onBack,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final review = data.review;
    return BullPageShell(
      title: data.title,
      onBack: onBack,
      progress: review == null
          ? null
          : Semantics(
              label: data.busy ? data.loadingLabel : null,
              liveRegion: data.busy,
              child: BullFadingLinearProgress(trigger: data.busy),
            ),
      scrollable: review != null,
      body: review == null
          ? BullDetailsSkeleton(loadingLabel: data.loadingLabel, actionCount: 1)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BullAmountHero(
                  amount: data.hidden ? '••••' : review.amount,
                  unit: review.unit,
                  sign: data.hidden
                      ? BullAmountSign.none
                      : BullAmountSign.credit,
                  fiat: data.hidden ? null : review.fiat,
                ),
                const Gap(BullSpacing.lg),
                BullDetailsTable(framed: false, items: facts),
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
                label: review.confirm,
                onPressed: data.busy ? null : onConfirm,
              ),
            ),
    );
  }
}

final class ArkBoardReviewData {
  final String amount;
  final String unit;
  final String? fiat;
  final String confirm;
  final String? failure;

  const ArkBoardReviewData({
    required this.amount,
    required this.unit,
    this.fiat,
    required this.confirm,
    required this.failure,
  });
}
