import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:custom_sliding_segmented_control/custom_sliding_segmented_control.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/bull_tokens.dart';

/// Full-width sliding segmented control.
class BullSegmented extends StatefulWidget {
  const BullSegmented({
    super.key,
    required this.items,
    this.initialValue,
    required this.onSelected,
    this.labelBuilder,
    this.disabledItems = const {},
    this.fitLabels = false,
    this.outlined = false,
    this.height = BullSpacing.xl + BullSpacing.xs,
  }) : assert(items.length > 0, 'BullSegmented requires at least one item');

  /// The ordered set of segment values, displayed as labels by default.
  final Set<String> items;

  /// The initially selected value (defaults to the first item).
  final String? initialValue;

  /// Fired with the selected value.
  final ValueChanged<String> onSelected;

  /// Resolves a display label without changing the identity of the segment.
  final String Function(String)? labelBuilder;

  /// Values that cannot be selected.
  final Set<String> disabledItems;
  final double height;

  /// Grows the control to fit translated labels at the current text scale.
  final bool fitLabels;

  /// A hairline frame with an ink-filled selection and uppercase labels
  /// instead of the grey track, as in the Send settings sheet.
  final bool outlined;

  @override
  State<BullSegmented> createState() => _BullSegmentedState();
}

class _BullSegmentedState extends State<BullSegmented> {
  static const _innerPadding = 4.0;
  static const _outlinedInnerPadding = 3.0;
  static const _segmentPadding = 12.0;
  static const _outlinedSegmentPadding = 4.0;
  static const _outlinedRadius = 2.0;
  static const _outlinedThumbRadius = 3.0;

  late String selectedSegment;

  @override
  void initState() {
    super.initState();
    selectedSegment = widget.initialValue ?? widget.items.first;
  }

  // The sliding control moves its thumb when initialValue changes, so the
  // label styling has to follow or the two disagree after a parent rebuild.
  @override
  void didUpdateWidget(covariant BullSegmented oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != oldWidget.initialValue ||
        !widget.items.contains(selectedSegment)) {
      selectedSegment = widget.initialValue ?? widget.items.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    // The selected thumb takes the page colour and the track sits a step
    // away from it, in both themes: light thumb on a grey track, black thumb
    // on a dark grey track.
    final dark = Theme.of(context).brightness == Brightness.dark;
    String labelFor(String item) => widget.labelBuilder?.call(item) ?? item;
    final outlined = widget.outlined;
    final innerPadding = outlined ? _outlinedInnerPadding : _innerPadding;
    final segmentPadding = outlined ? _outlinedSegmentPadding : _segmentPadding;
    TextStyle styleFor(String item) {
      final selected = item == selectedSegment;
      final disabled = widget.disabledItems.contains(item);
      if (outlined) {
        return context.bullType.sectionLabel.copyWith(
          letterSpacing: 1,
          color: selected
              ? colors.onActionButton
              : disabled
              ? colors.outline.withValues(alpha: 0.5)
              : colors.textMuted,
        );
      }
      return selected
          ? context.bullType.label.copyWith(color: colors.primaryText)
          : disabled
          ? context.bullType.label.copyWith(
              fontWeight: FontWeight.w400,
              color: colors.outline.withValues(alpha: 0.5),
            )
          : context.bullType.label.copyWith(
              fontWeight: FontWeight.w400,
              color: colors.secondary,
            );
    }

    String shown(String item) =>
        outlined ? labelFor(item).toUpperCase() : labelFor(item);
    final radius = BorderRadius.circular(
      outlined ? _outlinedRadius : context.bullShapes.button,
    );
    Widget control(double height) => Center(
      child: ClipRRect(
        borderRadius: radius,
        clipBehavior: Clip.antiAliasWithSaveLayer,
        child: CustomSlidingSegmentedControl<String>(
          height: height,
          initialValue: widget.initialValue ?? widget.items.first,
          onValueChanged: (v) {
            if (widget.disabledItems.contains(v)) return;
            setState(() => selectedSegment = v);
            widget.onSelected(v);
          },
          innerPadding: EdgeInsets.all(innerPadding),
          padding: segmentPadding,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInToLinear,
          isStretch: true,
          customSegmentSettings: CustomSegmentSettings(),
          decoration: outlined
              ? BoxDecoration(
                  color: colors.transparent,
                  border: Border.all(color: colors.outline),
                  borderRadius: radius,
                )
              : BoxDecoration(
                  color: dark
                      ? colors.surfaceContainer
                      : colors.textMuted.withValues(alpha: 0.1),
                  borderRadius: radius,
                ),
          thumbDecoration: BoxDecoration(
            color: outlined ? colors.actionButton : colors.background,
            borderRadius: outlined
                ? BorderRadius.circular(_outlinedThumbRadius)
                : radius,
          ),
          children: {
            for (final item in widget.items)
              // One role for every segment, so a control reads at the same
              // size on every screen; the selection shows by colour and weight.
              item: Semantics(
                button: true,
                enabled: !widget.disabledItems.contains(item),
                selected: item == selectedSegment,
                inMutuallyExclusiveGroup: true,
                // Uppercase is drawn only: the spoken name stays as written.
                label: outlined ? labelFor(item) : null,
                excludeSemantics: outlined,
                child: Text(shown(item), style: styleFor(item)),
              ),
          },
        ),
      ),
    );
    if (!widget.fitLabels) return control(widget.height);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth) return control(widget.height);
        final labelWidth = math.max(
          1.0,
          (constraints.maxWidth - 2 * innerPadding) / widget.items.length -
              2 * segmentPadding,
        );
        var height = widget.height;
        for (final item in widget.items) {
          final label = shown(item);
          for (final style in [
            if (outlined)
              styleFor(item)
            else ...[
              context.bullType.label,
              context.bullType.label.copyWith(fontWeight: FontWeight.w400),
            ],
          ]) {
            final painter = TextPainter(
              text: TextSpan(text: label, style: style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout(maxWidth: labelWidth);
            height = math.max(height, painter.height + 16);
            painter.dispose();
          }
        }
        return control(height);
      },
    );
  }
}
