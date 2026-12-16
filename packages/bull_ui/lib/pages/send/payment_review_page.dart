import 'package:bull_ui/bull_ui.dart';

/// Payment review chrome shared by Send and the atlas. The caller resolves the
/// facts, current action (including external signing), and recovery messages.
class PaymentReviewPage extends StatelessWidget {
  final String title;
  final List<String> stepLabels;
  final String Function(int, String) stepSemanticLabel;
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
    required this.stepLabels,
    required this.stepSemanticLabel,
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
          BullStepBar(
            labels: stepLabels,
            currentStep: 2,
            semanticLabel: stepSemanticLabel,
          ),
          const Gap(BullSpacing.lg),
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
            const Gap(BullSpacing.md),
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
