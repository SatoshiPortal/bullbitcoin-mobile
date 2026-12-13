import 'package:bull_ui/bull_ui.dart';

final class ArkSettingsData {
  final bool? enabled;
  final bool busy;
  final String? failure;

  const ArkSettingsData({
    required this.enabled,
    required this.busy,
    required this.failure,
  });
}

final class ArkSettingsCopy {
  final String title;
  final String settingsOffTitle;
  final String settingsOffBody;
  final String settingsWalletRow;
  final String arkInfo;
  final String vtxos;
  final String boardToArk;
  final String exits;
  final String backgroundNotice;
  final String unavailable;
  final String retry;

  const ArkSettingsCopy({
    required this.title,
    required this.settingsOffTitle,
    required this.settingsOffBody,
    required this.settingsWalletRow,
    required this.arkInfo,
    required this.vtxos,
    required this.boardToArk,
    required this.exits,
    required this.backgroundNotice,
    required this.unavailable,
    required this.retry,
  });
}

class ArkSettingsPage extends StatelessWidget {
  final ArkSettingsData data;
  final ArkSettingsCopy copy;
  final Widget? nextRound;
  final VoidCallback onBack;
  final VoidCallback onRetry;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onAccount;
  final VoidCallback? onInfo;
  final VoidCallback? onVtxos;
  final VoidCallback? onBoard;
  final VoidCallback? onExits;

  const ArkSettingsPage({
    super.key,
    required this.data,
    required this.copy,
    required this.nextRound,
    required this.onBack,
    required this.onRetry,
    required this.onToggle,
    required this.onAccount,
    required this.onInfo,
    required this.onVtxos,
    required this.onBoard,
    required this.onExits,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: copy.title, onBack: onBack),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (data.failure case final failure?)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: BullSpacing.md,
                        ),
                        // Refused: why, in red, as the app shows it.
                        child: BullText(
                          failure,
                          role: BullTextRole.body,
                          fontWeight: FontWeight.w500,
                          color: context.bull.error,
                          textAlign: TextAlign.center,
                          maxLines: 5,
                        ),
                      ),
                    if (data.enabled case final enabled?) ...[
                      _ToggleRow(
                        label: copy.title,
                        value: enabled,
                        onChanged: onToggle,
                      ),
                      if (enabled)
                        ?nextRound
                      else
                        _OffState(
                          title: copy.settingsOffTitle,
                          body: copy.settingsOffBody,
                        ),
                      // Every Ark entry is hidden while Ark is off; turning
                      // it on is the only action left on the screen.
                      if (enabled) ...[
                        BullSettingsEntryItem(
                          icon: BullIcons.accountBalanceWallet,
                          title: copy.settingsWalletRow,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: BullSpacing.lg,
                          ),
                          onTap: onAccount,
                        ),
                        for (final row in [
                          (
                            icon: BullIcons.accountBalance,
                            label: copy.arkInfo,
                            action: onInfo,
                          ),
                          (
                            icon: BullIcons.accountTree,
                            label: copy.vtxos,
                            action: onVtxos,
                          ),
                          if (onBoard != null)
                            (
                              icon: BullIcons.arrowUpward,
                              label: copy.boardToArk,
                              action: onBoard,
                            ),
                          if (onExits != null)
                            (
                              icon: BullIcons.warningAmber,
                              label: copy.exits,
                              action: onExits,
                            ),
                        ])
                          BullSettingsEntryItem(
                            icon: row.icon,
                            title: row.label,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: BullSpacing.lg,
                            ),
                            onTap: row.action,
                          ),
                        Padding(
                          padding: const EdgeInsets.all(BullSpacing.md),
                          child: BullText(
                            copy.backgroundNotice,
                            role: BullTextRole.caption,
                            color: context.bull.textMuted,
                          ),
                        ),
                      ],
                    ] else
                      _LoadingOrRetry(
                        loading: data.busy,
                        onRetry: onRetry,
                        unavailable: copy.unavailable,
                        retry: copy.retry,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _ToggleRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.lg,
        BullSpacing.xxs,
        BullSpacing.lg,
        BullSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(child: BullText(label, role: BullTextRole.body)),
          Semantics(
            label: label,
            child: BullSwitch(value: value, onChanged: onChanged),
          ),
        ],
      ),
    );
  }
}

/// Displays the countdown text resolved by the feature's round observer.
class ArkNextRoundCard extends StatelessWidget {
  final String label;
  final String value;

  const ArkNextRoundCard({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      BullSpacing.md,
      BullSpacing.zero,
      BullSpacing.md,
      BullSpacing.sm,
    ),
    child: BullBorderedTile(
      backgroundColor: context.bull.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullText(
            label,
            role: BullTextRole.label,
            color: context.bull.textMuted,
          ),
          const Gap(BullSpacing.xs),
          Row(
            children: [
              ExcludeSemantics(
                child: BullIcon(BullIcons.schedule, color: context.bull.text),
              ),
              const Gap(BullSpacing.sm),
              Expanded(child: BullText(value, role: BullTextRole.subtitle)),
            ],
          ),
        ],
      ),
    ),
  );
}

class _OffState extends StatelessWidget {
  final String title;
  final String body;

  const _OffState({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.lg,
        BullSpacing.md,
        BullSpacing.lg,
        BullSpacing.lg,
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: BullIcon(
              BullIcons.warningAmber,
              size: 28,
              color: colors.text,
            ),
          ),
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            child: BullText(
              title,
              role: BullTextRole.subtitle,
              textAlign: TextAlign.center,
            ),
          ),
          const Gap(BullSpacing.xs),
          BullText(
            body,
            role: BullTextRole.body,
            color: colors.textMuted,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _LoadingOrRetry extends StatelessWidget {
  final bool loading;
  final VoidCallback onRetry;

  final String unavailable;
  final String retry;

  const _LoadingOrRetry({
    required this.loading,
    required this.onRetry,
    required this.unavailable,
    required this.retry,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(BullSpacing.xl),
      child: Center(
        child: loading
            ? const BullLoader.small()
            : BullErrorState(
                message: unavailable,
                retryLabel: retry,
                onRetry: onRetry,
              ),
      ),
    );
  }
}
