import 'package:bull_ui/bull_ui.dart';

class ExchangeAccessPage extends StatelessWidget {
  final String settingsTitle;
  final String settingsLabel;
  final String settingsOnHint;
  final String settingsOffHint;
  final String logoutIncomplete;
  final String retryLogout;
  final String expiring;
  final String unreadable;
  final String exchangeTradingRetry;
  final String reset;
  final String settingsErrorSavingSetting;
  final String settingsAccountSettingsTitle;
  final String signIn;
  final bool showControls;
  final bool showIncomplete;
  final bool showUnreadable;
  final bool showExpiring;
  final bool showError;
  final bool signedIn;
  final bool enabled;
  final bool busy;
  final bool activationAllowed;
  final bool canChange;
  final VoidCallback onBack;
  final VoidCallback onRetrySignOut;
  final VoidCallback onRetry;
  final VoidCallback onReset;
  final VoidCallback onOpenAccount;
  final VoidCallback onAuthenticate;
  final ValueChanged<bool> onChanged;
  final String description;
  final Widget? footer;

  const ExchangeAccessPage({
    required this.settingsTitle,
    required this.settingsLabel,
    required this.settingsOnHint,
    required this.settingsOffHint,
    required this.logoutIncomplete,
    required this.retryLogout,
    required this.expiring,
    required this.unreadable,
    required this.exchangeTradingRetry,
    required this.reset,
    required this.settingsErrorSavingSetting,
    required this.settingsAccountSettingsTitle,
    required this.signIn,
    required this.showControls,
    required this.showIncomplete,
    required this.showUnreadable,
    required this.showExpiring,
    required this.showError,
    required this.signedIn,
    required this.enabled,
    required this.busy,
    required this.activationAllowed,
    required this.canChange,
    required this.onBack,
    required this.onRetrySignOut,
    required this.onRetry,
    required this.onReset,
    required this.onOpenAccount,
    required this.onAuthenticate,
    required this.onChanged,
    required this.description,
    this.footer,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      body: SafeArea(
        child: Column(
          children: [
            BullTopBar(title: settingsTitle, onBack: onBack),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showControls && (activationAllowed || signedIn)) ...[
                      MergeSemantics(
                        child: Row(
                          children: [
                            Expanded(
                              child: BullText(
                                settingsLabel,
                                style: context.bullType.body,
                              ),
                            ),
                            BullSwitch(
                              value: enabled,
                              onChanged: !canChange ? null : onChanged,
                            ),
                          ],
                        ),
                      ),
                      const Gap(12),
                      BullText(description, style: context.bullType.body),
                      const Gap(12),
                      BullText(
                        enabled ? settingsOnHint : settingsOffHint,
                        style: context.bullType.body,
                      ),
                    ],
                    if (showIncomplete) ...[
                      BullText(logoutIncomplete, style: context.bullType.body),
                      const Gap(16),
                      BullButton.primary(
                        label: retryLogout,
                        onPressed: busy ? null : onRetrySignOut,
                      ),
                    ],
                    if (showUnreadable || showExpiring) ...[
                      BullText(
                        showExpiring ? expiring : unreadable,
                        style: context.bullType.body,
                      ),
                      const Gap(16),
                      BullButton.primary(
                        label: exchangeTradingRetry,
                        onPressed: busy ? null : onRetry,
                      ),
                      const Gap(12),
                      BullButton.secondary(
                        label: reset,
                        onPressed: busy ? null : onReset,
                      ),
                    ],
                    if (showError) ...[
                      const Gap(16),
                      BullText(
                        settingsErrorSavingSetting,
                        style: context.bullType.body,
                      ),
                    ],
                    if (showControls &&
                        (signedIn || (activationAllowed && enabled))) ...[
                      const Gap(24),
                      BullButton.primary(
                        label: signedIn ? settingsAccountSettingsTitle : signIn,
                        onPressed: busy
                            ? null
                            : signedIn
                            ? onOpenAccount
                            : onAuthenticate,
                      ),
                    ],
                    if (footer case final footer?) ...[const Gap(24), footer],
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
