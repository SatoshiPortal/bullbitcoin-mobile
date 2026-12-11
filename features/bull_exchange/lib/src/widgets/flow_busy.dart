import 'package:bull_ui/bull_ui.dart' show BullFadingLinearProgress;
import 'package:material_ui/material_ui.dart';

/// Holds a flow page. While [busy] the page stays on screen as its step works
/// without the user, instead of a blank waiting page: its taps wait, and the
/// line under the top bar runs as on a flow status page. Every page carries
/// one, so turning it on keeps the page's state.
class FlowBusy extends StatelessWidget {
  const FlowBusy({super.key, required this.child, this.busy = false});

  final Widget child;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final top =
        MediaQuery.paddingOf(context).top +
        (AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight);
    return Stack(
      children: [
        AbsorbPointer(absorbing: busy, child: child),
        Positioned(
          top: top,
          left: 0,
          right: 0,
          height: 3,
          child: BullFadingLinearProgress(trigger: busy),
        ),
      ],
    );
  }
}

/// A flow page: [child] held by an idle [FlowBusy].
Page<void> flowPage(LocalKey key, Widget child) => MaterialPage(
  key: key,
  child: FlowBusy(child: child),
);

/// [pages] with the top one held busy while the flow works.
List<Page<void>> withBusyTop(List<Page<void>> pages) => switch (pages) {
  [
    ...final below,
    MaterialPage<void>(:final key, child: FlowBusy(:final child)),
  ] =>
    [
      ...below,
      MaterialPage<void>(
        key: key,
        child: FlowBusy(busy: true, child: child),
      ),
    ],
  _ => pages,
};

/// The pages of a step over [base]: its own page on top, or none while it
/// works without the user, when the page that asked for it stays, held busy.
List<Page<void>> stepPages(List<Page<void>> base, Page<void>? step) =>
    step == null ? withBusyTop(base) : [...base, step];
