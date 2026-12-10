import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages/ark/ark_review_facts.dart';

final class ArkBoardData {
  final String title;
  final bool busy;
  final ArkBoardReviewData? review;

  const ArkBoardData({
    required this.title,
    required this.busy,
    required this.review,
  });
}

class ArkBoardView extends StatelessWidget {
  final ArkBoardData data;
  final List<Widget> facts;
  final Widget? icon;
  final VoidCallback onBack;
  final VoidCallback? onConfirm;

  const ArkBoardView({
    super.key,
    required this.data,
    required this.facts,
    required this.icon,
    required this.onBack,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final review = data.review;
    final bottom = review == null
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Like the app's confirm screens: why it was refused, in red, right
              // above the button. Nothing was signed, so the user may try again.
              if (review.failure case final failure? when !data.busy)
                Padding(
                  padding: const EdgeInsets.only(bottom: BullSpacing.xs),
                  child: Semantics(
                    liveRegion: true,
                    child: BullText(
                      failure,
                      role: BullTextRole.body,
                      fontWeight: FontWeight.w500,
                      color: context.bull.error,
                      textAlign: TextAlign.center,
                      maxLines: 5,
                    ),
                  ),
                ),
              BullButton.primary(
                // An expired review is priced again by the same button.
                label: review.confirm,
                height: 56,
                onPressed: onConfirm,
              ),
            ],
          );
    return BullScaffold(
      backgroundColor: context.bull.background,
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.lg,
                  BullSpacing.sm,
                  BullSpacing.lg,
                  BullSpacing.lg,
                ),
                child: bottom,
              ),
            ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                top: BullSpacing.lg,
                bottom: BullSpacing.sm,
              ),
              child: BullTopBar(
                title: data.title,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(data.title, role: BullTextRole.subtitle),
                ),
                onBack: onBack,
              ),
            ),
            BullFadingLinearProgress(
              height: 3,
              trigger: data.busy,
              backgroundColor: context.bull.background,
              foregroundColor: context.bull.primary,
            ),
            Expanded(child: _body(review)),
          ],
        ),
      ),
    );
  }

  Widget _body(ArkBoardReviewData? review) {
    if (review == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [BullLoader.large()],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.md,
        BullSpacing.lg,
        BullSpacing.md,
        BullSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ArkReviewHeader(
            title: review.title,
            amount: review.amount,
            icon: icon,
          ),
          const Gap(BullSpacing.xl),
          ArkReviewFacts(children: facts),
        ],
      ),
    );
  }
}

final class ArkBoardReviewData {
  final String title;
  final String amount;
  final String confirm;
  final String? failure;

  const ArkBoardReviewData({
    required this.title,
    required this.amount,
    required this.confirm,
    required this.failure,
  });
}
