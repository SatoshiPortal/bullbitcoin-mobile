import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show AlignmentDirectional, CloseButton, IconButton, Size;

/// A close button, the failure in red and a retry button: what the
/// exchange's embedded web flows show when they cannot load.
final class ExchangeFailurePanel extends StatelessWidget {
  final String message;
  final String retryLabel;
  final VoidCallback? onClose;
  final VoidCallback? onRetry;

  const ExchangeFailurePanel({
    required this.message,
    required this.retryLabel,
    required this.onClose,
    required this.onRetry,
    super.key,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: CloseButton(
            onPressed: onClose,
            style: IconButton.styleFrom(minimumSize: const Size.square(48)),
          ),
        ),
        const Gap(BullSpacing.md),
        Semantics(
          liveRegion: true,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: context.bullType.body.copyWith(color: context.bull.error),
          ),
        ),
        const Gap(BullSpacing.md),
        BullButton.secondary(label: retryLabel, onPressed: onRetry),
      ],
    ),
  );
}
