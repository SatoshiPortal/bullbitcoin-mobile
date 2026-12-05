import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_segmented_style.dart';
import 'package:custom_sliding_segmented_control/custom_sliding_segmented_control.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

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
    this.height,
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

  /// Overrides the style's height.
  final double? height;

  /// Grows the control to fit translated labels at the current text scale.
  final bool fitLabels;

  @override
  State<BullSegmented> createState() => _BullSegmentedState();
}

class _BullSegmentedState extends State<BullSegmented> {
  static const _segmentPadding = 12.0;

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
    // The track sits one step from the page and the thumb on the page colour by
    // default, in both brightnesses; a preset supplies its own pair.
    final style = context.bullSegmentedStyle;
    final trackBorder = style.trackBorder;
    final height = widget.height ?? style.height;
    final innerPadding = style.innerPadding;
    String labelFor(String item) {
      final label = widget.labelBuilder?.call(item) ?? item;
      return style.uppercase ? label.toUpperCase() : label;
    }

    // One role for every segment, so a control reads at the same size on every
    // screen; the selection shows by colour and weight.
    TextStyle segmentStyle(FontWeight weight, Color color) => context.bullType
        .of(style.labelRole)
        .copyWith(
          fontWeight: weight,
          letterSpacing: style.labelTracking,
          color: color,
        );

    Widget control(double height) => Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(context.bullShapes.button),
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
          padding: _segmentPadding,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInToLinear,
          isStretch: true,
          customSegmentSettings: CustomSegmentSettings(),
          decoration: BoxDecoration(
            color: style.track,
            border: trackBorder == null ? null : Border.all(color: trackBorder),
            borderRadius: BorderRadius.circular(context.bullShapes.button),
          ),
          thumbDecoration: BoxDecoration(
            color: style.thumb,
            borderRadius: BorderRadius.circular(context.bullShapes.button),
          ),
          children: {
            for (final item in widget.items)
              item: Semantics(
                button: true,
                enabled: !widget.disabledItems.contains(item),
                selected: item == selectedSegment,
                inMutuallyExclusiveGroup: true,
                child: Text(
                  labelFor(item),
                  style: item == selectedSegment
                      ? segmentStyle(
                          style.selectedWeight,
                          style.selectedForeground,
                        )
                      : widget.disabledItems.contains(item)
                      ? segmentStyle(
                          style.foregroundWeight,
                          style.disabledForeground,
                        )
                      : segmentStyle(style.foregroundWeight, style.foreground),
                ),
              ),
          },
        ),
      ),
    );
    if (!widget.fitLabels) return control(height);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth) return control(height);
        final labelWidth = math.max(
          1.0,
          (constraints.maxWidth - 2 * innerPadding) / widget.items.length -
              2 * _segmentPadding,
        );
        var fittedHeight = height;
        for (final item in widget.items) {
          final label = labelFor(item);
          for (final weight in [style.selectedWeight, style.foregroundWeight]) {
            final painter = TextPainter(
              text: TextSpan(
                text: label,
                style: context.bullType
                    .of(style.labelRole)
                    .copyWith(
                      fontWeight: weight,
                      letterSpacing: style.labelTracking,
                    ),
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout(maxWidth: labelWidth);
            fittedHeight = math.max(fittedHeight, painter.height + 16);
            painter.dispose();
          }
        }
        return control(fittedHeight);
      },
    );
  }
}
