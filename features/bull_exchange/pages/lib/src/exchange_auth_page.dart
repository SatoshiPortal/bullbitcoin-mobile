import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_failure_panel.dart';

class ExchangeAuthPage extends StatelessWidget {
  final bool busy;
  final Widget? content;
  final String? error;
  final VoidCallback? onExit;
  final VoidCallback? onRetry;
  final bool _unavailable;

  const ExchangeAuthPage.loading({super.key})
    : busy = true,
      content = null,
      error = null,
      onExit = null,
      onRetry = null,
      _unavailable = false;

  const ExchangeAuthPage.failure({
    this.error,
    required this.onExit,
    required this.onRetry,
    super.key,
  }) : busy = false,
       content = null,
       _unavailable = false;

  const ExchangeAuthPage.browsing({required this.content, super.key})
    : busy = false,
      error = null,
      onExit = null,
      onRetry = null,
      _unavailable = false;

  const ExchangeAuthPage.unavailable({
    required this.onExit,
    required this.onRetry,
    super.key,
  }) : _unavailable = true,
       busy = false,
       content = null,
       error = null;

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    if (_unavailable) {
      return BullScaffold(
        body: SafeArea(
          child: Column(
            children: [
              BullTopBar(
                title: loc.exchangeAccessSettingsTitle,
                onBack: onExit,
              ),
              Padding(
                padding: const EdgeInsets.all(BullSpacing.page),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      loc.exchangeTradingUnavailable,
                      style: context.bullType.body.copyWith(
                        color: context.bull.textMuted,
                      ),
                    ),
                    const Gap(BullSpacing.md),
                    BullButton.primary(
                      label: loc.exchangeTradingRetry,
                      uppercase: true,
                      onPressed: onRetry,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return BullScaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullFadingLinearProgress(trigger: busy),
            Expanded(
              child: switch (onRetry) {
                final retry? => ExchangeFailurePanel(
                  message: error ?? loc.oopsSomethingWentWrong,
                  retryLabel: loc.retry,
                  onClose: onExit,
                  onRetry: retry,
                ),
                _ => content ?? const SizedBox.shrink(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Presents the login failure; the caller owns dismissal and retry.
abstract final class ExchangeAuthLoginFailureDialog {
  static Future<bool?> show(
    BuildContext context, {
    String? message,
    bool useRootNavigator = true,
  }) => BullDialog.show<bool>(
    context: context,
    useRootNavigator: useRootNavigator,
    builder: (dialogContext) => build(
      dialogContext,
      message: message,
      onAcknowledge: () => Navigator.of(dialogContext).pop(false),
      onRetry: () => Navigator.of(dialogContext).pop(true),
    ),
  );

  // BullDialog must receive the AlertDialog directly to preserve its chrome.
  static AlertDialog build(
    BuildContext context, {
    String? message,
    required VoidCallback onAcknowledge,
    required VoidCallback onRetry,
  }) {
    final loc = ExchangeLocalizations.of(context);
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.bullShapes.sheet),
      ),
      title: Text(loc.exchangeAuthLoginFailedTitle),
      content: Text(message ?? loc.exchangeAuthLoginFailedMessage),
      actions: [
        BullButton.secondary(
          label: loc.exchangeAuthLoginFailedOkButton,
          onPressed: onAcknowledge,
          size: BullButtonSize.small,
          compact: true,
        ),
        BullButton.secondary(
          label: loc.retry,
          onPressed: onRetry,
          size: BullButtonSize.small,
          compact: true,
        ),
      ],
    );
  }
}
