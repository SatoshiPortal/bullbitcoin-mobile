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
      bottomNavigationBar: data.enabled == true
          ? switch (onExits) {
              final exits? => SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    BullSpacing.page,
                    BullSpacing.xs,
                    BullSpacing.page,
                    BullSpacing.md,
                  ),
                  child: SizedBox(
                    height: 48,
                    child: Center(
                      child: BullTextLink(text: copy.exits, onTap: exits),
                    ),
                  ),
                ),
              ),
              null => null,
            }
          : null,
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
                          horizontal: BullSpacing.page,
                        ),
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
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: BullSpacing.page,
                        ),
                        child: BullListGroup(
                          children: [
                            BullListRow(
                              title: copy.title,
                              trailing: Semantics(
                                label: copy.title,
                                child: BullSwitch(
                                  value: enabled,
                                  onChanged: onToggle,
                                ),
                              ),
                              showChevron: false,
                            ),
                            if (enabled) ...[
                              ?nextRound,
                              BullListRow(
                                title: copy.settingsWalletRow,
                                onTap: onAccount,
                              ),
                              BullListRow(title: copy.vtxos, onTap: onVtxos),
                              BullListRow(
                                title: copy.boardToArk,
                                onTap: onBoard,
                              ),
                              BullListRow(title: copy.arkInfo, onTap: onInfo),
                            ],
                          ],
                        ),
                      ),
                      if (enabled)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            BullSpacing.page,
                            BullSpacing.md,
                            BullSpacing.page,
                            BullSpacing.zero,
                          ),
                          child: BullText(
                            copy.backgroundNotice,
                            role: BullTextRole.caption,
                            color: context.bull.textMuted,
                          ),
                        )
                      else
                        _OffState(
                          title: copy.settingsOffTitle,
                          body: copy.settingsOffBody,
                        ),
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

/// Displays the countdown text resolved by the feature's round observer.
class ArkNextRoundCard extends StatelessWidget {
  final String label;
  final String value;

  const ArkNextRoundCard({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) =>
      BullListRow(title: label, value: value, showChevron: false);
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
        BullSpacing.page,
        BullSpacing.xl,
        BullSpacing.page,
        BullSpacing.lg,
      ),
      child: Column(
        children: [
          Semantics(
            header: true,
            child: BullText(
              title.toUpperCase(),
              role: BullTextRole.display,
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
    if (loading) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullFadingLinearProgress(trigger: true),
          BullShimmerLine(),
          BullShimmerLine(width: 200),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.all(BullSpacing.xl),
      child: Center(
        child: BullErrorState(
          message: unavailable,
          retryLabel: retry,
          onRetry: onRetry,
        ),
      ),
    );
  }
}
