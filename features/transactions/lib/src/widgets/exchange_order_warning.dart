import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show EdgeInsetsDirectional;

/// An inline retry for an exchange read that left usable cached data visible.
final class ExchangeOrderWarning extends StatelessWidget {
  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  const ExchangeOrderWarning({
    super.key,
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      decoration: BoxDecoration(
        color: context.bull.warningContainer,
        border: Border.all(color: context.bull.warning),
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(BullSpacing.sm, 0, 0, 0),
      child: Row(
        children: [
          Expanded(child: BullText(message, style: context.bullType.body)),
          BullInlineTextButton(
            onPressed: onRetry,
            child: BullText(retryLabel, style: context.bullType.label),
          ),
        ],
      ),
    ),
  );
}
