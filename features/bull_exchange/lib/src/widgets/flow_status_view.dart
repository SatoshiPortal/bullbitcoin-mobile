import 'package:bull_ui/bull_ui.dart'
    show
        BullActionStack,
        BullButton,
        BullFadingLinearProgress,
        BullPageShell,
        BullSpacing,
        BullStackAction,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';

/// One action of a [FlowStatusView].
final class FlowAction {
  final String label;
  final VoidCallback onPressed;
  final bool primary;

  const FlowAction(this.label, this.onPressed, {this.primary = true});
}

/// The page a flow shows for a step state that is waiting, failed or ended:
/// a title, an optional message, a top-bar line while [busy], and the exits the
/// state has. Every exit is an event of the flow.
///
/// The app bar's back is [onBack], never one implied by the navigator: a
/// flow's pages live in the flow's own navigator, whose first page can't pop,
/// and popping it would skip the flow machine. A state with no way back says
/// so with `onBack: null`.
class FlowStatusView extends StatelessWidget {
  const FlowStatusView({
    super.key,
    required this.title,
    required this.onBack,
    this.headline,
    this.message,
    this.busy = false,
    this.isError = false,
    this.actions = const [],
    this.inkPrimary = false,
  });

  final String title;

  /// Sends the flow's back event; null shows no back.
  final VoidCallback? onBack;
  final String? headline;
  final String? message;
  final bool busy;
  final bool isError;
  final List<FlowAction> actions;

  /// The first action in ink rather than red (prototype `.btn.ink`), for an
  /// exit that commits nothing, such as Stay.
  final bool inkPrimary;

  @override
  Widget build(BuildContext context) {
    final headline = this.headline;
    final message = this.message;
    final primary = actions.where((action) => action.primary).toList();
    final secondary = actions.where((action) => !action.primary).toList();
    BullStackAction stack(FlowAction action) =>
        BullStackAction(label: action.label, onPressed: action.onPressed);
    final first = primary.firstOrNull;
    return BullPageShell(
      title: title,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: busy),
      body: Padding(
        padding: const EdgeInsets.only(top: BullSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (headline != null) ...[
              Text(
                headline,
                textAlign: TextAlign.center,
                style: context.bullType.sheetTitle.copyWith(
                  color: context.bull.text,
                ),
              ),
              const Gap(BullSpacing.sm),
            ],
            if (message != null)
              Semantics(
                liveRegion: isError,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: context.bullType.body.copyWith(
                    color: isError
                        ? context.bull.error
                        : context.bull.textMuted,
                  ),
                ),
              ),
          ],
        ),
      ),
      // Only quiet exits, as on a dead end whose one way out is Leave
      // (prototype `.btn.line`): outlined, never red.
      footer: switch (first) {
        final first? => BullActionStack(
          ink: inkPrimary,
          primary: stack(first),
          secondary: [
            for (final action in [...primary, ...secondary])
              if (!identical(action, first)) stack(action),
          ],
        ),
        null when secondary.isEmpty => null,
        null => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: BullSpacing.xs,
          children: [
            for (final action in secondary)
              BullButton.secondary(
                label: action.label,
                onPressed: action.onPressed,
                uppercase: true,
              ),
          ],
        ),
      },
    );
  }
}
