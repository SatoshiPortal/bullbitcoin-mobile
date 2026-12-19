import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'exchange_failure_panel.dart';

class ExchangeAuthPage extends StatelessWidget {
  final bool busy;
  final Widget? content;
  final String? error;
  final String? retryLabel;
  final VoidCallback? onExit;
  final VoidCallback? onRetry;
  final ({String title, String message, String retryLabel})? _unavailable;

  const ExchangeAuthPage.loading({super.key})
    : busy = true,
      content = null,
      error = null,
      retryLabel = null,
      onExit = null,
      onRetry = null,
      _unavailable = null;

  const ExchangeAuthPage.failure({
    required String this.error,
    required String this.retryLabel,
    required this.onExit,
    required this.onRetry,
    super.key,
  }) : busy = false,
       content = null,
       _unavailable = null;

  const ExchangeAuthPage.browsing({required this.content, super.key})
    : busy = false,
      error = null,
      retryLabel = null,
      onExit = null,
      onRetry = null,
      _unavailable = null;

  const ExchangeAuthPage.unavailable({
    required String title,
    required String message,
    required String retryLabel,
    required this.onExit,
    required this.onRetry,
    super.key,
  }) : _unavailable = (title: title, message: message, retryLabel: retryLabel),
       busy = false,
       content = null,
       error = null,
       retryLabel = null;

  @override
  Widget build(BuildContext context) {
    if (_unavailable case final unavailable?) {
      return BullScaffold(
        body: SafeArea(
          child: Column(
            children: [
              BullTopBar(title: unavailable.title, onBack: onExit),
              Padding(
                padding: const EdgeInsets.all(BullSpacing.page),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      unavailable.message,
                      style: context.bullType.body.copyWith(
                        color: context.bull.textMuted,
                      ),
                    ),
                    const Gap(BullSpacing.md),
                    BullButton.primary(
                      label: unavailable.retryLabel,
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
              child: switch ((error, retryLabel)) {
                (final message?, final retry?) => ExchangeFailurePanel(
                  message: message,
                  retryLabel: retry,
                  onClose: onExit,
                  onRetry: onRetry,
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
  // BullDialog must receive the AlertDialog directly to preserve its chrome.
  static AlertDialog build(
    BuildContext context, {
    required String title,
    required String message,
    required String acknowledgeLabel,
    required String retryLabel,
    required VoidCallback onAcknowledge,
    required VoidCallback onRetry,
  }) => AlertDialog(
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(context.bullShapes.sheet),
    ),
    title: Text(title),
    content: Text(message),
    actions: [
      BullButton.secondary(
        label: acknowledgeLabel,
        onPressed: onAcknowledge,
        size: BullButtonSize.small,
        compact: true,
      ),
      BullButton.secondary(
        label: retryLabel,
        onPressed: onRetry,
        size: BullButtonSize.small,
        compact: true,
      ),
    ],
  );
}
