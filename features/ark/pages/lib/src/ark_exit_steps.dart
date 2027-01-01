import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/ark_localizations.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

enum ArkExitStepState { done, current, upcoming }

enum ArkExitDisplayStatus {
  none,
  pending,
  claimable,
  submitted,
  claimed,
  failed,
  canceled,
  unknown,
}

String arkExitDisplayStatusLabel(
  ArkLocalizations loc,
  ArkExitDisplayStatus status,
) => switch (status) {
  ArkExitDisplayStatus.none => loc.arkExitStatusNone,
  ArkExitDisplayStatus.pending => loc.arkExitStatusPending,
  ArkExitDisplayStatus.claimable => loc.arkExitStatusClaimable,
  ArkExitDisplayStatus.submitted => loc.arkExitStatusSubmitted,
  ArkExitDisplayStatus.claimed => loc.arkExitStatusClaimed,
  ArkExitDisplayStatus.failed => loc.arkExitStatusFailed,
  ArkExitDisplayStatus.canceled => loc.exitStatusCanceled,
  ArkExitDisplayStatus.unknown => loc.arkExitStatusUnknown,
};

class ArkExitStep {
  final String title;
  final String detail;
  final ArkExitStepState state;

  const ArkExitStep({
    required this.title,
    required this.detail,
    required this.state,
  });
}

List<ArkExitStep>? arkExitStepsFor(
  ArkLocalizations loc, {
  required ArkExitDisplayStatus status,
  required bool hasClaimableHeight,
  int? delayBlocksLeft,
}) {
  if (status == ArkExitDisplayStatus.unknown ||
      status == ArkExitDisplayStatus.failed ||
      status == ArkExitDisplayStatus.canceled ||
      status == ArkExitDisplayStatus.none) {
    return null;
  }
  final pending = status == ArkExitDisplayStatus.pending;
  final unrolling = pending && !hasClaimableHeight;
  final delaying = pending && hasClaimableHeight;
  final delayDetail = !pending
      ? loc.arkExitStepDelayDone
      : !hasClaimableHeight
      ? loc.arkExitStepDelayUnknown
      : delayBlocksLeft != null && delayBlocksLeft > 0
      ? loc.exitStepDelayBlocksLeft(delayBlocksLeft)
      : loc.arkExitStepDelayWaiting;
  return [
    ArkExitStep(
      title: loc.arkExitStepStarted,
      detail: loc.arkExitStepStartedDetail,
      state: ArkExitStepState.done,
    ),
    ArkExitStep(
      title: loc.arkExitStepUnrolling,
      detail: unrolling
          ? loc.arkExitStepUnrollingPending
          : loc.arkExitStepUnrollingDone,
      state: unrolling ? ArkExitStepState.current : ArkExitStepState.done,
    ),
    ArkExitStep(
      title: loc.arkExitStepDelay,
      detail: delayDetail,
      state: switch ((unrolling, delaying)) {
        (true, _) => ArkExitStepState.upcoming,
        (_, true) => ArkExitStepState.current,
        _ => ArkExitStepState.done,
      },
    ),
    ArkExitStep(
      title: loc.arkExitStepClaim,
      detail: switch (status) {
        ArkExitDisplayStatus.claimable => loc.arkExitStepClaimReady,
        ArkExitDisplayStatus.submitted => loc.arkExitStepClaimSubmitted,
        ArkExitDisplayStatus.claimed => loc.arkExitStepClaimed,
        _ => loc.arkExitStepClaimUpcoming,
      },
      state: switch (status) {
        ArkExitDisplayStatus.claimed => ArkExitStepState.done,
        ArkExitDisplayStatus.claimable ||
        ArkExitDisplayStatus.submitted => ArkExitStepState.current,
        _ => ArkExitStepState.upcoming,
      },
    ),
  ];
}

/// Vertical timeline of an exit's observed stages. Every stage exposes its
/// state in the semantics label, not only through colour.
class ArkExitSteps extends StatelessWidget {
  final List<ArkExitStep> steps;

  const ArkExitSteps({super.key, required this.steps});

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final colors = context.bull;
    return Container(
      padding: const EdgeInsets.all(BullSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, step) in steps.indexed)
            Semantics(
              container: true,
              label:
                  '${step.title}, ${switch (step.state) {
                    ArkExitStepState.done => loc.arkExitStepDoneSemantics,
                    ArkExitStepState.current => loc.arkExitStepCurrentSemantics,
                    ArkExitStepState.upcoming => loc.arkExitStepUpcomingSemantics,
                  }}. ${step.detail}',
              excludeSemantics: true,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: BullSpacing.lg,
                      child: Column(
                        children: [
                          _Marker(state: step.state),
                          if (index < steps.length - 1)
                            Expanded(
                              child: Container(
                                width: 2,
                                margin: const EdgeInsets.symmetric(
                                  vertical: BullSpacing.xxs,
                                ),
                                color: step.state == ArkExitStepState.done
                                    ? colors.success
                                    : colors.outlineVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Gap(BullSpacing.sm),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom: index < steps.length - 1
                              ? BullSpacing.md
                              : BullSpacing.zero,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            BullText(
                              step.title,
                              role: BullTextRole.body,
                              fontWeight: FontWeight.w600,
                              color: step.state == ArkExitStepState.upcoming
                                  ? colors.textMuted
                                  : colors.text,
                            ),
                            const Gap(BullSpacing.xxs),
                            BullText(
                              step.detail,
                              role: BullTextRole.caption,
                              color: colors.textMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Marker extends StatelessWidget {
  final ArkExitStepState state;

  const _Marker({required this.state});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return switch (state) {
      ArkExitStepState.done => Container(
        width: BullSpacing.lg,
        height: BullSpacing.lg,
        decoration: BoxDecoration(
          color: colors.success,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: BullIcon(BullIcons.check, size: 16, color: colors.onPrimary),
        ),
      ),
      ArkExitStepState.current => Container(
        width: BullSpacing.lg,
        height: BullSpacing.lg,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: colors.primary, width: 2),
        ),
        child: Center(
          child: Container(
            width: BullSpacing.xs,
            height: BullSpacing.xs,
            decoration: BoxDecoration(
              color: colors.primary,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
      ArkExitStepState.upcoming => Container(
        width: BullSpacing.lg,
        height: BullSpacing.lg,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: colors.outlineVariant, width: 2),
        ),
      ),
    };
  }
}
