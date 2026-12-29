import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:custom_sliding_segmented_control/custom_sliding_segmented_control.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/known_intrinsic_height.dart';
import '../theme/bull_tokens.dart';

/// Full-width sliding segmented control.
class BullSegmented extends StatefulWidget {
  const BullSegmented({
    super.key,
    required this.items,
    this.initialValue,
    required this.onSelected,
    this.labelBuilder,
    this.semanticLabelBuilder,
    this.disabledItems = const {},
    this.fitLabels = false,
    this.outlined = false,
    this.compact = false,
    this.controlled = false,
    this.allowEmptySelection = false,
    this.labelStyle,
    this.height = BullSpacing.xl + BullSpacing.xs,
  }) : assert(items.length > 0, 'BullSegmented requires at least one item');

  /// The ordered set of segment values, displayed as labels by default.
  final Set<String> items;

  /// The initially selected value (defaults to the first item unless
  /// [allowEmptySelection] is set).
  final String? initialValue;

  /// Fired with the selected value.
  final ValueChanged<String> onSelected;

  /// Resolves a display label without changing the identity of the segment.
  final String Function(String)? labelBuilder;

  /// Resolves an accessible label for a segment without changing its text.
  final String Function(String)? semanticLabelBuilder;

  /// Values that cannot be selected.
  final Set<String> disabledItems;
  final double height;

  /// Grows the control to fit translated labels at the current text scale.
  final bool fitLabels;

  /// A hairline frame with an ink-filled selection and uppercase labels
  /// instead of the grey track, as in the Send settings sheet.
  final bool outlined;

  /// Draws a compact proportional pill centered inside a 48 dp tap target.
  final bool compact;

  /// Leaves selection driven solely by [initialValue] until the parent updates.
  final bool controlled;

  /// Leaves the track unselected when no initial value is supplied.
  final bool allowEmptySelection;

  /// Optional typography for the standard and compact styles.
  final TextStyle? labelStyle;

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
  static const _compactInnerPadding = 3.0;
  static const _compactSegmentPadding = 8.0;
  static const _compactMinThumbHeight = 28.0;

  late String? selectedSegment;

  String? get _initialSegment =>
      widget.initialValue ??
      (widget.allowEmptySelection ? null : widget.items.first);

  String? get _selectedSegment =>
      widget.controlled ? _initialSegment : selectedSegment;

  @override
  void initState() {
    super.initState();
    selectedSegment = _initialSegment;
  }

  // The sliding control moves its thumb when initialValue changes, so the
  // label styling has to follow or the two disagree after a parent rebuild.
  @override
  void didUpdateWidget(covariant BullSegmented oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != oldWidget.initialValue ||
        widget.allowEmptySelection != oldWidget.allowEmptySelection ||
        widget.controlled ||
        (selectedSegment != null && !widget.items.contains(selectedSegment))) {
      selectedSegment = _initialSegment;
    }
  }

  String _labelFor(String item) => widget.labelBuilder?.call(item) ?? item;

  String? _semanticLabelFor(String item) =>
      widget.semanticLabelBuilder?.call(item);

  TextStyle _labelStyle(BuildContext context) =>
      widget.labelStyle ?? context.bullType.label;

  TextStyle _segmentTextStyle(
    BuildContext context,
    BullTheme colors,
    String item,
  ) {
    final style = _labelStyle(context);
    if (item == _selectedSegment) {
      return style.copyWith(color: colors.primaryText);
    }
    if (widget.disabledItems.contains(item)) {
      return style.copyWith(
        fontWeight: FontWeight.w400,
        color: colors.outline.withValues(alpha: 0.5),
      );
    }
    return style.copyWith(fontWeight: FontWeight.w400, color: colors.secondary);
  }

  Color _trackColor(BullTheme colors, bool dark) =>
      dark ? colors.surfaceContainer : colors.textMuted.withValues(alpha: 0.1);

  void _select(String item) {
    if (widget.disabledItems.contains(item)) return;
    if (!widget.controlled) {
      setState(() => selectedSegment = item);
    }
    widget.onSelected(item);
  }

  double _measureMaxLabelHeight(BuildContext context) {
    final baseStyle = _labelStyle(context);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    var maxHeight = 0.0;
    for (final item in widget.items) {
      final label = _labelFor(item);
      for (final weight in [baseStyle.fontWeight, FontWeight.w400]) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: baseStyle.copyWith(fontWeight: weight),
          ),
          textDirection: textDirection,
          textScaler: textScaler,
          maxLines: 1,
        )..layout();
        maxHeight = math.max(maxHeight, painter.height);
        painter.dispose();
      }
    }
    return maxHeight;
  }

  Widget _buildCompact(BuildContext context, BullTheme colors, bool dark) {
    final radius = BorderRadius.circular(context.bullShapes.button);
    final itemsList = widget.items.toList(growable: false);
    final count = itemsList.length;
    final selected = _selectedSegment;
    final selectedIndex = selected == null
        ? 0
        : math.max(0, itemsList.indexOf(selected));
    final alignX = count <= 1 ? 0.0 : -1.0 + 2.0 * selectedIndex / (count - 1);

    final thumbHeight = math.max(
      _compactMinThumbHeight,
      _measureMaxLabelHeight(context) + 8.0,
    );
    final visualTrackHeight = thumbHeight + _compactInnerPadding * 2;
    final hitHeight = math.max(BullSizes.touchTarget, visualTrackHeight);

    final visualTrack = Container(
      height: visualTrackHeight,
      padding: const EdgeInsets.all(_compactInnerPadding),
      decoration: BoxDecoration(
        color: _trackColor(colors, dark),
        borderRadius: radius,
      ),
      child: selected == null
          ? null
          : AnimatedAlign(
              alignment: AlignmentDirectional(alignX, 0),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInToLinear,
              child: FractionallySizedBox(
                widthFactor: 1 / count,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.background,
                    borderRadius: radius,
                  ),
                ),
              ),
            ),
    );

    return SizedBox(
      height: hitHeight,
      child: Stack(
        alignment: Alignment.center,
        children: [
          visualTrack,
          Row(
            children: [
              for (final item in itemsList)
                Expanded(
                  child: Semantics(
                    container: true,
                    button: true,
                    enabled: !widget.disabledItems.contains(item),
                    selected: item == _selectedSegment,
                    inMutuallyExclusiveGroup: true,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: radius,
                        onTap: widget.disabledItems.contains(item)
                            ? null
                            : () => _select(item),
                        child: SizedBox(
                          height: hitHeight,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: _compactSegmentPadding,
                              ),
                              child: Text(
                                _labelFor(item),
                                semanticsLabel: _semanticLabelFor(item),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _segmentTextStyle(context, colors, item),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    // The selected thumb takes the page colour and the track sits a step
    // away from it, in both themes: light thumb on a grey track, black thumb
    // on a dark grey track.
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (widget.compact) {
      return _buildCompact(context, colors, dark);
    }

    final outlined = widget.outlined;
    final innerPadding = outlined ? _outlinedInnerPadding : _innerPadding;
    final segmentPadding = outlined ? _outlinedSegmentPadding : _segmentPadding;
    TextStyle styleFor(String item) {
      final selected = item == _selectedSegment;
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
      return _segmentTextStyle(context, colors, item);
    }

    String shown(String item) =>
        outlined ? _labelFor(item).toUpperCase() : _labelFor(item);
    final radius = BorderRadius.circular(
      outlined ? _outlinedRadius : context.bullShapes.button,
    );
    // The sliding control lays out through a LayoutBuilder, which cannot
    // answer an intrinsic height, so its known height answers instead: a
    // form in a BullScrollableColumn (IntrinsicHeight) can hold it.
    Widget control(double height) => KnownIntrinsicHeight(
      height: height + 2 * innerPadding + (outlined ? 2 : 0),
      child: Center(
        child: ClipRRect(
          borderRadius: radius,
          clipBehavior: Clip.antiAliasWithSaveLayer,
          child: CustomSlidingSegmentedControl<String>(
            height: height,
            initialValue: widget.initialValue ?? widget.items.first,
            onValueChanged: _select,
            onTapSegment: widget.controlled
                ? (segment) {
                    if (segment != null) _select(segment);
                    return false;
                  }
                : null,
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
                    color: _trackColor(colors, dark),
                    borderRadius: radius,
                  ),
            thumbDecoration: BoxDecoration(
              // The slider needs an anchor even while the track is unselected.
              color: _selectedSegment == null
                  ? colors.transparent
                  : outlined
                  ? colors.actionButton
                  : colors.background,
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
                  selected: item == _selectedSegment,
                  inMutuallyExclusiveGroup: true,
                  // Uppercase is drawn only: the spoken name stays as written.
                  label: outlined
                      ? (_semanticLabelFor(item) ?? _labelFor(item))
                      : null,
                  excludeSemantics: outlined,
                  child: Text(
                    shown(item),
                    semanticsLabel: outlined ? null : _semanticLabelFor(item),
                    style: styleFor(item),
                  ),
                ),
            },
          ),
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
              _labelStyle(context),
              _labelStyle(context).copyWith(fontWeight: FontWeight.w400),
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

/// Full-width multi-select segmented control matching [BullSegmented]'s visual
/// grammar, allowing zero, one, or multiple segments to be active at once.
class BullMultiSegmented extends StatelessWidget {
  const BullMultiSegmented({
    super.key,
    required this.items,
    required this.selectedValues,
    required this.onToggled,
    this.labelBuilder,
    this.semanticLabelBuilder,
    this.disabledItems = const {},
    this.fitLabels = false,
    this.outlined = false,
    this.exclusive = false,
    this.labelStyle,
    this.height = BullSizes.touchTarget,
  }) : assert(
         items.length > 0,
         'BullMultiSegmented requires at least one item',
       );

  /// The ordered set of segment values, displayed as labels by default.
  final Set<String> items;

  /// The currently selected values.
  final Set<String> selectedValues;

  /// Fired with the tapped segment value so the caller can toggle or normalize
  /// selection across one or more rows.
  final ValueChanged<String> onToggled;

  /// Resolves a display label without changing the identity of the segment.
  final String Function(String)? labelBuilder;

  /// Resolves an accessible label for a segment without changing its text.
  final String Function(String)? semanticLabelBuilder;

  /// Values that cannot be toggled.
  final Set<String> disabledItems;

  /// Minimum segment height (defaults to [BullSizes.touchTarget], 48 dp).
  final double height;

  /// Grows the control to fit translated labels at the current text scale.
  final bool fitLabels;

  /// A hairline frame with an ink-filled selection and uppercase labels,
  /// matching [BullSegmented.outlined].
  final bool outlined;

  /// Whether the caller keeps at most one value selected, announced to screen
  /// readers as a choice between the segments.
  final bool exclusive;

  /// Optional typography for the standard style.
  final TextStyle? labelStyle;

  static const _innerPadding = BullSpacing.xxs;
  static const _outlinedInnerPadding = 3.0;
  static const _segmentGap = BullSpacing.xxs;
  static const _segmentPadding = BullSpacing.xs;
  static const _outlinedSegmentPadding = BullSpacing.xxs;
  static const _outlinedRadius = 2.0;
  static const _outlinedThumbRadius = 3.0;

  /// The room a label has on one line when [segments] share a standard control
  /// of [width].
  static double labelWidth(double width, int segments) =>
      (width - 2 * _innerPadding - (segments - 1) * _segmentGap) / segments -
      2 * _segmentPadding;

  String _labelFor(String item) => labelBuilder?.call(item) ?? item;

  String? _semanticLabelFor(String item) => semanticLabelBuilder?.call(item);

  TextStyle _resolvedLabelStyle(BuildContext context) =>
      labelStyle ?? context.bullType.label;

  Color _trackColor(BullTheme colors, bool dark) =>
      dark ? colors.surfaceContainer : colors.textMuted.withValues(alpha: 0.1);

  TextStyle _styleFor(
    BuildContext context,
    BullTheme colors,
    String item, {
    required bool selected,
    required bool disabled,
  }) {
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
    final style = _resolvedLabelStyle(context);
    if (selected) {
      return style.copyWith(color: colors.primaryText);
    }
    if (disabled) {
      return style.copyWith(
        fontWeight: FontWeight.w400,
        color: colors.outline.withValues(alpha: 0.5),
      );
    }
    return style.copyWith(fontWeight: FontWeight.w400, color: colors.secondary);
  }

  String _shown(String item) =>
      outlined ? _labelFor(item).toUpperCase() : _labelFor(item);

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final itemsList = items.toList(growable: false);
    final innerPadding = outlined ? _outlinedInnerPadding : _innerPadding;
    final segmentPadding = outlined ? _outlinedSegmentPadding : _segmentPadding;
    final radius = BorderRadius.circular(
      outlined ? _outlinedRadius : context.bullShapes.button,
    );
    final thumbRadius = BorderRadius.circular(
      outlined ? _outlinedThumbRadius : context.bullShapes.button,
    );
    final minSegmentHeight = math.max(BullSizes.touchTarget, height);

    Widget buildControl(double segmentHeight) => KnownIntrinsicHeight(
      height: segmentHeight + 2 * innerPadding + (outlined ? 2 : 0),
      child: DecoratedBox(
        decoration: outlined
            ? BoxDecoration(
                color: colors.transparent,
                border: Border.all(color: colors.outline),
                borderRadius: radius,
              )
            : BoxDecoration(
                color: _trackColor(colors, dark),
                borderRadius: radius,
              ),
        child: Padding(
          padding: EdgeInsets.all(innerPadding),
          child: Row(
            children: [
              for (var i = 0; i < itemsList.length; i++) ...[
                if (i > 0) const SizedBox(width: _segmentGap),
                Expanded(
                  child: _buildSegment(
                    context,
                    colors,
                    itemsList[i],
                    segmentHeight: segmentHeight,
                    segmentPadding: segmentPadding,
                    thumbRadius: thumbRadius,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (!fitLabels) return buildControl(minSegmentHeight);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth) return buildControl(minSegmentHeight);
        final totalGaps = (itemsList.length - 1) * _segmentGap;
        final labelWidth = math.max(
          1.0,
          (constraints.maxWidth -
                      2 * innerPadding -
                      (outlined ? 2 : 0) -
                      totalGaps) /
                  itemsList.length -
              2 * segmentPadding,
        );
        var segmentHeight = minSegmentHeight;
        final baseStyle = _resolvedLabelStyle(context);
        final textDirection = Directionality.of(context);
        final textScaler = MediaQuery.textScalerOf(context);
        for (final item in itemsList) {
          final label = _shown(item);
          final styles = outlined
              ? [
                  _styleFor(
                    context,
                    colors,
                    item,
                    selected: selectedValues.contains(item),
                    disabled: disabledItems.contains(item),
                  ),
                ]
              : [baseStyle, baseStyle.copyWith(fontWeight: FontWeight.w400)];
          for (final style in styles) {
            final painter = TextPainter(
              text: TextSpan(text: label, style: style),
              textDirection: textDirection,
              textScaler: textScaler,
            )..layout(maxWidth: labelWidth);
            segmentHeight = math.max(segmentHeight, painter.height + 16);
            painter.dispose();
          }
        }
        return buildControl(segmentHeight);
      },
    );
  }

  Widget _buildSegment(
    BuildContext context,
    BullTheme colors,
    String item, {
    required double segmentHeight,
    required double segmentPadding,
    required BorderRadius thumbRadius,
  }) {
    final selected = selectedValues.contains(item);
    final disabled = disabledItems.contains(item);
    return Semantics(
      container: true,
      button: true,
      enabled: !disabled,
      selected: selected,
      inMutuallyExclusiveGroup: exclusive ? true : null,
      // Uppercase is drawn only: the spoken name stays as written.
      label: outlined ? (_semanticLabelFor(item) ?? _labelFor(item)) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        height: segmentHeight,
        decoration: BoxDecoration(
          color: selected
              ? (outlined ? colors.actionButton : colors.background)
              : colors.transparent,
          borderRadius: thumbRadius,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: thumbRadius,
            onTap: disabled ? null : () => onToggled(item),
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: segmentPadding),
                child: ExcludeSemantics(
                  excluding: outlined,
                  child: Text(
                    _shown(item),
                    semanticsLabel: outlined ? null : _semanticLabelFor(item),
                    textAlign: TextAlign.center,
                    style: _styleFor(
                      context,
                      colors,
                      item,
                      selected: selected,
                      disabled: disabled,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
