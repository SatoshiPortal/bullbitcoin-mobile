import 'package:bull_ui/bull_ui.dart';

final class ArkVtxoDetailsData {
  final String amount;
  final String headline;
  final String? warning;
  final String? note;
  final bool noteWarning;
  final bool canRenew;
  final ArkVtxoDetailTone tone;
  final List<ArkVtxoDetailRowData> rows;

  const ArkVtxoDetailsData({
    required this.amount,
    required this.headline,
    required this.warning,
    required this.note,
    required this.noteWarning,
    required this.canRenew,
    required this.tone,
    required this.rows,
  });
}

final class ArkVtxoDetailsCopy {
  final String vtxoDetails;
  final String vtxosRenew;

  const ArkVtxoDetailsCopy({
    required this.vtxoDetails,
    required this.vtxosRenew,
  });
}

class ArkVtxoDetailsView extends StatelessWidget {
  final ArkVtxoDetailsData data;
  final ArkVtxoDetailsCopy copy;
  final VoidCallback onBack;
  final VoidCallback? onRenew;

  const ArkVtxoDetailsView({
    super.key,
    required this.data,
    required this.copy,
    required this.onBack,
    required this.onRenew,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final (icon, iconColor, iconBackground, statusColor) = switch (data.tone) {
      ArkVtxoDetailTone.expired => (
        BullIcons.close,
        colors.error,
        colors.errorContainer,
        colors.error,
      ),
      ArkVtxoDetailTone.expiring => (
        BullIcons.schedule,
        colors.warning,
        colors.warningContainer,
        colors.warning,
      ),
      ArkVtxoDetailTone.locked => (
        BullIcons.sync,
        colors.textMuted,
        colors.surfaceContainer,
        colors.textMuted,
      ),
      ArkVtxoDetailTone.active => (
        BullIcons.schedule,
        colors.textMuted,
        colors.surfaceContainer,
        colors.text,
      ),
      ArkVtxoDetailTone.other => (
        BullIcons.schedule,
        colors.textMuted,
        colors.surfaceContainer,
        colors.textMuted,
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullTopBar(title: copy.vtxoDetails, onBack: onBack),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.md,
              BullSpacing.xxs,
              BullSpacing.md,
              BullSpacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (data.warning case final message?) ...[
                  BullText(
                    message,
                    role: BullTextRole.label,
                    color: context.bull.textMuted,
                  ),
                  const Gap(BullSpacing.sm),
                ],

                const Gap(BullSpacing.md),
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: iconBackground,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: BullIcon(icon, size: 28, color: iconColor),
                    ),
                  ),
                ),
                const Gap(BullSpacing.sm),
                BullText(
                  data.amount,
                  role: BullTextRole.headline,
                  textAlign: TextAlign.center,
                  fontWeight: FontWeight.w700,
                ),
                const Gap(BullSpacing.xxs),
                BullText(
                  data.headline,
                  role: BullTextRole.body,
                  textAlign: TextAlign.center,
                  color: statusColor,
                ),
                const Gap(BullSpacing.lg),
                BullDetailsTable(
                  items: [
                    for (final row in data.rows)
                      BullDetailsTableItem(
                        label: row.label,
                        displayValue: row.displayValue,
                        copyValue: row.copyValue,
                        copiedMessage: row.copiedMessage,
                      ),
                  ],
                ),
                if (data.note case final note?) ...[
                  const Gap(BullSpacing.md),
                  if (data.noteWarning)
                    BullInfoCard(
                      description: note,
                      tagColor: context.bull.tertiary,
                      bgColor: context.bull.warningContainer,
                    )
                  else
                    BullText(
                      note,
                      role: BullTextRole.label,
                      color: context.bull.textMuted,
                    ),
                ],
              ],
            ),
          ),
        ),
        if (data.canRenew)
          Padding(
            padding: const EdgeInsets.all(BullSpacing.md),
            child: BullButton.primary(
              label: copy.vtxosRenew,
              onPressed: onRenew,
            ),
          ),
      ],
    );
  }
}

enum ArkVtxoDetailTone { active, expiring, expired, locked, other }

final class ArkVtxoDetailRowData {
  final String label;
  final String displayValue;
  final String? copyValue;
  final String copiedMessage;

  const ArkVtxoDetailRowData({
    required this.label,
    required this.displayValue,
    this.copyValue,
    this.copiedMessage = '',
  });
}
