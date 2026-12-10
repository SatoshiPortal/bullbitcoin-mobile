import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeAuthView extends StatelessWidget {
  final bool busy;
  final Widget? content;
  final String? error;
  final VoidCallback onExit;
  final VoidCallback onRetry;
  final ({String title, String message, String retryLabel})? _unavailable;

  const ExchangeAuthView({
    required this.busy,
    required this.onExit,
    required this.onRetry,
    this.content,
    this.error,
    super.key,
  }) : _unavailable = null;

  const ExchangeAuthView.unavailable({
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
    return SafeArea(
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
    );
  }
}
