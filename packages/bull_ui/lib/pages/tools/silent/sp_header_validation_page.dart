import 'package:bull_ui/bull_ui.dart';

import '../../overview/wallet_detail_history.dart';

/// Header validation (prototype `sp-headers`): its status beside a dot, what
/// it means for payments, the block progress, and the wrong-chain warning
/// with the way to another server.
class SpHeaderValidationPage extends StatelessWidget {
  final String title;
  final String status;
  final BullStatusTone tone;
  final String? description;
  final ({String title, String body})? warning;
  final double? progress;
  final String progressLabel;
  final String percentLabel;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onBack;

  const SpHeaderValidationPage({
    super.key,
    required this.title,
    required this.status,
    required this.tone,
    required this.progress,
    required this.progressLabel,
    required this.percentLabel,
    this.description,
    this.warning,
    this.actionLabel,
    this.onAction,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final action = actionLabel;
    return BullPageShell(
      title: title,
      onBack: onBack ?? () => Navigator.maybePop(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            child: Row(
              children: [
                BullStatusDot(tone: tone),
                const Gap(BullSpacing.xs),
                Expanded(
                  child: Text(
                    status,
                    style: type.label.copyWith(
                      color: colors.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (description case final text?) ...[
            const Gap(BullSpacing.xs),
            Text(text, style: type.body.copyWith(color: colors.textMuted)),
          ],
          if (progress case final value?) ...[
            const Gap(BullSpacing.md),
            Semantics(
              label: progressLabel.isEmpty ? status : progressLabel,
              value: percentLabel,
              child: ExcludeSemantics(
                child: WalletDetailProgressTrack(value: value),
              ),
            ),
            const Gap(BullSpacing.xxs),
            ExcludeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      progressLabel,
                      style: type.caption.copyWith(color: colors.textMuted),
                    ),
                  ),
                  Text(
                    percentLabel,
                    style: type.caption.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
          ],
          if (warning case final notice?) ...[
            const Gap(BullSpacing.md),
            BullNotice(
              title: notice.title,
              body: notice.body,
              tone: BullNoticeTone.warning,
              icon: BullIcons.warningAmber,
              onTap: onAction,
              actionHint: action,
            ),
          ],
          const Gap(BullSpacing.lg),
        ],
      ),
      footer: action == null
          ? null
          : BullButton.secondary(
              label: action,
              uppercase: true,
              onPressed: onAction,
            ),
    );
  }
}
