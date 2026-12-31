import 'package:flutter/widgets.dart';

import '../theme/bull_tokens.dart';

/// Page content above actions pinned to the bottom of the screen.
///
/// [child] takes the remaining height and owns its scrolling; [actions] stay
/// within thumb reach, above the keyboard and the system inset, whatever the
/// length of the content.
final class BullPinnedActions extends StatelessWidget {
  /// The page content, usually a scroll view.
  final Widget child;

  /// The primary action and the actions that go with it.
  final Widget actions;

  /// False when the host has already applied the page gutter.
  final bool applyHorizontalPadding;

  const BullPinnedActions({
    super.key,
    required this.child,
    required this.actions,
    this.applyHorizontalPadding = true,
  });

  /// [actions] with the insets of the pinned slot, for a host that already
  /// owns one, such as a scaffold's bottom bar.
  static Widget bar({
    required Widget actions,
    bool applyHorizontalPadding = true,
  }) => Builder(
    builder: (context) => Padding(
      // In a resizing scaffold body this inset has already been consumed.
      // A scaffold's bottom navigation slot instead receives the full inset.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: BullSpacing.md),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            applyHorizontalPadding ? BullSpacing.page : 0,
            BullSpacing.sm,
            applyHorizontalPadding ? BullSpacing.page : 0,
            0,
          ),
          child: actions,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: child),
        bar(actions: actions, applyHorizontalPadding: applyHorizontalPadding),
      ],
    );
  }
}
