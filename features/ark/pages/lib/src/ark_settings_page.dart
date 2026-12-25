import 'package:bull_ui/bull_ui.dart';

import 'ark_l10n.dart' show arkLocalizationsOf;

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

final class ArkSettingsAutoswapData {
  final bool enabled;
  final String summary;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onEdit;

  const ArkSettingsAutoswapData({
    required this.enabled,
    required this.summary,
    required this.onToggle,
    required this.onEdit,
  });
}

sealed class ArkNextRoundStatus {
  const ArkNextRoundStatus();
}

final class ArkNextRoundNow extends ArkNextRoundStatus {
  const ArkNextRoundNow();
}

final class ArkNextRoundInSeconds extends ArkNextRoundStatus {
  final int seconds;

  const ArkNextRoundInSeconds(this.seconds);
}

final class ArkNextRoundInMinutes extends ArkNextRoundStatus {
  final int minutes;

  const ArkNextRoundInMinutes(this.minutes);
}

final class ArkNextRoundPending extends ArkNextRoundStatus {
  const ArkNextRoundPending();
}

final class ArkNextRoundUnknown extends ArkNextRoundStatus {
  const ArkNextRoundUnknown();
}

class ArkSettingsPage extends StatelessWidget {
  final ArkSettingsData data;
  final Widget? nextRound;

  /// Null when the host cannot offer automatic transfers.
  final ArkSettingsAutoswapData? autoswap;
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
    required this.nextRound,
    this.autoswap,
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
    final loc = arkLocalizationsOf(context);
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
                      child: BullTextLink(text: loc.arkExits, onTap: exits),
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
            BullTopBar(title: loc.arkTitle, onBack: onBack),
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
                              title: loc.arkTitle,
                              trailing: Semantics(
                                label: loc.arkTitle,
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
                                title: loc.arkSettingsWalletRow,
                                onTap: onAccount,
                              ),
                              BullListRow(title: loc.arkVtxos, onTap: onVtxos),
                              BullListRow(
                                title: loc.arkBoardToArk,
                                onTap: onBoard,
                              ),
                              if (autoswap case final autoswap?) ...[
                                BullListRow(
                                  title: loc.arkAutoswap,
                                  trailing: Semantics(
                                    label: loc.arkAutoswap,
                                    child: BullSwitch(
                                      value: autoswap.enabled,
                                      onChanged: autoswap.onToggle,
                                    ),
                                  ),
                                  showChevron: false,
                                ),
                                BullListRow(
                                  title: loc.arkAutoswapSettings,
                                  subtitle: autoswap.summary,
                                  onTap: autoswap.onEdit,
                                ),
                              ],
                              BullListRow(title: loc.arkInfo, onTap: onInfo),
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
                            loc.arkBackgroundNotice,
                            role: BullTextRole.caption,
                            color: context.bull.textMuted,
                          ),
                        )
                      else
                        _OffState(
                          title: loc.arkSettingsOffTitle,
                          body: loc.arkSettingsOffBody,
                        ),
                    ] else
                      _LoadingOrRetry(
                        loading: data.busy,
                        onRetry: onRetry,
                        unavailable: loc.arkUnavailable,
                        retry: loc.arkRetry,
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
  final ArkNextRoundStatus status;

  const ArkNextRoundCard({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final value = switch (status) {
      ArkNextRoundNow() => loc.arkNextRoundNow,
      ArkNextRoundInSeconds(:final seconds) => loc.arkNextRoundSeconds(seconds),
      ArkNextRoundInMinutes(:final minutes) => loc.arkNextRoundMinutes(minutes),
      ArkNextRoundPending() => loc.arkLoading,
      ArkNextRoundUnknown() => loc.arkUnknown,
    };
    return BullListRow(
      title: loc.arkNextRound,
      value: value,
      showChevron: false,
    );
  }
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
