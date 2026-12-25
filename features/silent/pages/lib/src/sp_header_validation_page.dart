import '../generated/l10n/silent_localizations.dart' show SilentLocalizations;

import 'package:bull_ui/bull_ui.dart';

/// How header validation is shown wherever its status appears.
enum SpHeaderValidationDisplay {
  idle,
  validatingIdle,
  checkingSavedHeaders,
  syncingHeaders,
  reconnecting,
  valid,
  failed,
  invalidChain;

  String label(SilentLocalizations loc) => switch (this) {
    idle || validatingIdle => loc.silentHeaderValidationIdle,
    checkingSavedHeaders => loc.silentHeaderValidationReplay,
    syncingHeaders => loc.silentHeaderValidationInitialSync,
    reconnecting => loc.silentHeaderValidationReconnecting,
    valid => loc.silentHeaderValidationValid,
    failed => loc.silentHeaderValidationFailed,
    invalidChain => loc.silentHeaderValidationInvalidChain,
  };

  BullStatusTone get tone => switch (this) {
    valid => BullStatusTone.success,
    validatingIdle ||
    checkingSavedHeaders ||
    syncingHeaders ||
    reconnecting => BullStatusTone.warning,
    failed || invalidChain => BullStatusTone.error,
    idle => BullStatusTone.neutral,
  };

  bool get isValidating =>
      this == validatingIdle ||
      this == checkingSavedHeaders ||
      this == syncingHeaders;

  bool get offersServers => this == invalidChain || this == failed;
}

/// Header validation (prototype `sp-headers`): its status beside a dot, what
/// it means for payments, the block progress, and the wrong-chain warning
/// with the way to another server.
class SpHeaderValidationPage extends StatelessWidget {
  final SpHeaderValidationDisplay status;
  final double progress;
  final int? currentBlock;
  final int? totalBlock;
  final VoidCallback onOpenSettings;
  final VoidCallback? onBack;

  const SpHeaderValidationPage({
    super.key,
    required this.status,
    required this.progress,
    required this.currentBlock,
    required this.totalBlock,
    required this.onOpenSettings,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final loc = SilentLocalizations.of(context);
    final statusText = status.label(loc);
    final invalidChain = status == SpHeaderValidationDisplay.invalidChain;
    final offerServers = status.offersServers;
    final action = offerServers ? loc.silentSettingsBackendConfig : null;
    final current = currentBlock;
    final total = totalBlock;
    final progressLabel = current != null && total != null
        ? loc.silentScanBlockProgress('$current', '$total')
        : '';
    final percentLabel = loc.silentScanPercent('${(progress * 100).round()}');
    return BullPageShell(
      title: loc.silentHeaderValidationTitle,
      onBack: onBack ?? () => Navigator.maybePop(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            child: Row(
              children: [
                BullStatusDot(tone: status.tone),
                const Gap(BullSpacing.xs),
                Expanded(
                  child: Text(
                    statusText,
                    style: type.label.copyWith(
                      color: colors.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (status.isValidating) ...[
            const Gap(BullSpacing.xs),
            Text(
              loc.silentHeaderValidationDescription,
              style: type.body.copyWith(color: colors.textMuted),
            ),
          ],
          if (!invalidChain) ...[
            const Gap(BullSpacing.md),
            Semantics(
              label: progressLabel.isEmpty ? statusText : progressLabel,
              value: percentLabel,
              child: ExcludeSemantics(
                child: BullFadingLinearProgress(trigger: true, value: progress),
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
          if (invalidChain) ...[
            const Gap(BullSpacing.md),
            BullNotice(
              title: loc.silentHeaderValidationInvalidChain,
              body: loc.silentHeaderValidationInvalidChainDetail,
              tone: BullNoticeTone.warning,
              icon: BullIcons.warningAmber,
              onTap: onOpenSettings,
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
              onPressed: onOpenSettings,
            ),
    );
  }
}
