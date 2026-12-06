import 'package:material_ui/material_ui.dart';

import '../buttons/bull_action_dock.dart';
import '../chrome/bull_pattern_header.dart';
import '../chrome/bull_scaffold.dart';
import '../data_display/bull_amount_hero.dart';
import '../theme/bull_pattern_colors.dart';
import '../theme/bull_shapes.dart';
import '../theme/bull_surface_tone.dart';
import '../theme/bull_typography.dart';

/// The home page of a wallet: the pattern header with the balance hero, a
/// scrolling body and the action dock.
///
/// This is chrome plus slots, laid out as the prototype's home screen
/// (`#h-funded`). The screen owns the rhythm and nothing else: it has no
/// routing, no state and no business logic. The caller supplies the brand mark
/// [logo], the [topActions] widgets (the screen never invents an icon button),
/// the [child] body with its account rows and sections, and the [dockActions].
///
/// The header takes the top safe area, the dock keeps the bottom padding of the
/// prototype, and the whole page sits on `context.bull.surface` with no app bar.
class BullHomeScreen extends StatelessWidget {
  /// Creates a home screen around caller content.
  const BullHomeScreen({
    super.key,
    required this.amount,
    required this.unit,
    required this.dockActions,
    required this.child,
    this.fiat,
    this.status,
    this.networkLabel,
    this.logo,
    this.topActions = const <Widget>[],
    this.featuredDockIndex,
    this.dockStyle = BullDockStyle.hero,
    this.scheme = BullPatternScheme.bitcoin,
    this.safeAreaTop = true,
    this.onFlip,
    this.flipSemanticsLabel,
  });

  /// Height of the top line, in logical px, as the prototype's `.topline`.
  ///
  /// The line is a minimum: a network pill or action that grows with the text
  /// scale makes it taller instead of overflowing.
  static const double topLineHeight = 52;

  /// Gap between the top line and the amount, in logical px (`.big`'s
  /// `margin-top: 44px`).
  static const double heroTopGap = 44;

  /// Air below the hero, in logical px: the prototype's 40 px spacer. It sits
  /// on top of [headerPadding]'s 22 px foot, as `.hero`'s own padding does.
  static const double heroFootGap = 40;

  /// Inset of the header content, in logical px: `.hero`'s 20 px gutters and
  /// 22 px foot, added below the safe area.
  static const EdgeInsets headerPadding = EdgeInsets.fromLTRB(20, 0, 20, 22);

  /// Gap between two top actions and between the logo and the network pill,
  /// in logical px (`.topline`'s `gap: 10px`).
  static const double topLineGap = 10;

  /// Padding of the scrolling body, in logical px (`.body`'s 20 px gutters and
  /// the home screen's 8 px top offset).
  static const EdgeInsets bodyPadding = EdgeInsets.fromLTRB(20, 8, 20, 24);

  /// The formatted amount, supplied by the caller.
  final String amount;

  /// The unit suffix next to the amount, supplied by the caller.
  final String unit;

  /// The dock actions, supplied by the caller.
  final List<BullDockAction> dockActions;

  /// The scrolling body: account rows, sections and whatever the caller adds.
  final Widget child;

  /// The optional fiat value, already formatted.
  final String? fiat;

  /// The optional status widget below the hero's fiat line.
  final Widget? status;

  /// The optional network pill, such as `REGTEST`; the screen uppercases it.
  final String? networkLabel;

  /// The optional brand mark at the start of the top line.
  final Widget? logo;

  /// The widgets at the end of the top line, in reading order.
  final List<Widget> topActions;

  /// The index of the featured dock action, forwarded to [BullActionDock].
  final int? featuredDockIndex;

  /// The dock layout, forwarded to [BullActionDock].
  final BullDockStyle dockStyle;

  /// The fixed art palette of the header.
  final BullPatternScheme scheme;

  /// Whether the header starts below the top `MediaQuery` padding.
  final bool safeAreaTop;

  /// Called when the hero's flip control is tapped.
  final VoidCallback? onFlip;

  /// The flip control's own announcement.
  final String? flipSemanticsLabel;

  @override
  Widget build(BuildContext context) {
    final logo = this.logo;
    final networkLabel = this.networkLabel;
    final topActions = this.topActions;
    return BullScaffold(
      bottomNavigationBar: BullActionDock(
        actions: dockActions,
        featuredIndex: featuredDockIndex,
        style: dockStyle,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullPatternHeader(
            scheme: scheme,
            padding: headerPadding,
            safeAreaTop: safeAreaTop,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: topLineHeight),
                  child: Row(
                    children: [
                      if (logo != null) ...[
                        logo,
                        const SizedBox(width: topLineGap),
                      ],
                      Expanded(
                        child: networkLabel == null
                            ? const SizedBox.shrink()
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: _NetworkPill(label: networkLabel),
                              ),
                      ),
                      if (topActions.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: topLineGap,
                          children: topActions,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: heroTopGap),
                BullAmountHero(
                  amount: amount,
                  unit: unit,
                  fiat: fiat,
                  status: status,
                  tone: BullSurfaceTone.ink,
                  align: BullAmountAlign.start,
                  onFlip: onFlip,
                  flipSemanticsLabel: flipSemanticsLabel,
                ),
                const SizedBox(height: heroFootGap),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(padding: bodyPadding, child: child),
          ),
        ],
      ),
    );
  }
}

/// The small outlined label that names the active network on the pattern.
///
/// The prototype fills it with amber; on the pattern the header keeps its brand
/// art and uses the fixed ink hairline for the outline, so the pill reads on
/// every scheme.
class _NetworkPill extends StatelessWidget {
  const _NetworkPill({required this.label});

  /// Horizontal padding around the label, in logical px.
  static const double _horizontal = 6;

  /// Vertical padding around the label, in logical px.
  static const double _vertical = 2;

  /// The border width, in logical px.
  static const double _border = 1;

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: _horizontal,
        vertical: _vertical,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: BullPatternInk.hairline, width: _border),
        borderRadius: BorderRadius.circular(context.bullShapes.button),
      ),
      child: Text(
        label.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.bullType.caption.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: BullTypography.eyebrowLetterSpacing,
          color: BullPatternInk.text,
        ),
      ),
    );
  }
}
