import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeAuthPage extends StatelessWidget {
  final bool busy;
  final Widget? content;
  final String? error;
  final VoidCallback? onExit;
  final VoidCallback? onRetry;
  final ({String title, String message, String retryLabel})? _unavailable;

  const ExchangeAuthPage.loading({super.key})
    : busy = true,
      content = null,
      error = null,
      onExit = null,
      onRetry = null,
      _unavailable = null;

  const ExchangeAuthPage.failure({
    required String this.error,
    required this.onExit,
    required this.onRetry,
    super.key,
  }) : busy = false,
       content = null,
       _unavailable = null;

  const ExchangeAuthPage.browsing({required this.content, super.key})
    : busy = false,
      error = null,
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
       error = null;

  @override
  Widget build(BuildContext context) {
    if (_unavailable case final unavailable?) {
      return BullScaffold(
        body: SafeArea(
          child: Column(
            children: [
              BullTopBar(title: unavailable.title, onBack: onExit),
              const Gap(24),
              BullText(unavailable.message, style: context.bullType.body),
              const Gap(16),
              BullButton.primary(
                label: unavailable.retryLabel,
                onPressed: onRetry,
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullFadingLinearProgress(trigger: busy),
            Expanded(
              child: switch (error) {
                final message? => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CloseButton(onPressed: onExit),
                    BullInfoCard(
                      description: message,
                      tagColor: context.bull.error,
                      bgColor: context.bull.errorContainer,
                      onTap: onRetry,
                    ),
                  ],
                ),
                null => content ?? const SizedBox.shrink(),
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
