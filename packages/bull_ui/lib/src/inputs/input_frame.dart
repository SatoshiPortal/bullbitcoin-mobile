import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';

import '../buttons/bull_button_case.dart';
import '../layout/bull_attached_card.dart';
import '../layout/bull_field_group.dart';
import '../layout/gap.dart';
import '../theme/bull_icon.dart';
import '../theme/bull_shapes.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_input_action.dart';

TextStyle inputHintStyle(
  BuildContext context, {
  TextStyle? valueStyle,
  TextStyle? override,
}) => (valueStyle ?? context.bullType.body)
    .merge(override)
    .copyWith(
      color: context.bull.textMuted,
      fontStyle: override?.fontStyle ?? FontStyle.italic,
    );

// Bundled Bebas Neue and Golos Text both have a 0.70 em cap height.
// This keeps the unit's capitals near 84% of the number's digit height.
const _boxedUnitRatio = 0.84;

TextStyle inputUnitStyle(
  BuildContext context,
  TextStyle valueStyle,
  String unit,
) {
  final type = context.bullType;
  final size = valueStyle.fontSize ?? type.body.fontSize;
  final isPercent = unit == '%';
  final style = isPercent ? valueStyle : type.display;
  return style.copyWith(
    fontSize: size == null
        ? null
        : math.max(
            type.caption.fontSize ?? size,
            isPercent ? size : size * _boxedUnitRatio,
          ),
    color: context.bull.textMuted,
  );
}

String inputUnitText(BuildContext context, String unit) =>
    bullUpperCase(unit, Localizations.maybeLocaleOf(context));

Widget inputChoiceIndicator(
  BuildContext context, {
  required bool enabled,
  IconData icon = BullIcons.expandMore,
}) => BullIcon(
  icon,
  size: BullSizes.buttonIcon,
  color: enabled ? context.bull.text : context.bull.textMuted,
);

typedef InputFrameUnit = ({
  String value,
  String text,
  TextStyle style,
  String? actionLabel,
  VoidCallback? onTap,
});

/// The package-internal surface shared by editors and display-only inputs.
///
/// The editable adapter leaves validation, error announcements, the IME
/// and the system selection menu in Flutter's native input widgets.
final class InputFrame extends StatelessWidget {
  final String? label;
  final String? error;
  final String? helper;
  final Widget? child;
  final Widget? leading;
  final Widget? trailing;
  final BullInputAction? action;
  final bool shaded;
  final bool focused;
  final bool attachTop;
  final bool valueLink;
  final bool hasMutedValue;
  final bool filled;
  final Color? background;
  final TextStyle? valueStyle;
  final int? errorMaxLines;
  final double? contentVerticalInset;
  final InputFrameUnit? unit;
  final WidgetStatesController? editorStates;
  final Widget Function(BuildContext, InputDecoration)? editor;

  const InputFrame({
    super.key,
    this.label,
    this.error,
    this.helper,
    required Widget this.child,
    this.leading,
    this.trailing,
    this.action,
    this.shaded = false,
    this.focused = false,
    this.attachTop = false,
    this.valueLink = false,
    this.hasMutedValue = false,
    this.background,
    this.contentVerticalInset,
  }) : editor = null,
       editorStates = null,
       unit = null,
       errorMaxLines = null,
       filled = true,
       valueStyle = null;

  const InputFrame.editable({
    super.key,
    this.label,
    this.error,
    this.helper,
    this.leading,
    this.trailing,
    this.action,
    this.shaded = false,
    this.attachTop = false,
    this.background,
    this.valueStyle,
    this.errorMaxLines = 3,
    this.unit,
    this.filled = true,
    this.editorStates,
    required Widget Function(BuildContext, InputDecoration) this.editor,
  }) : child = null,
       contentVerticalInset = null,
       focused = false,
       valueLink = false,
       hasMutedValue = true,
       assert(action == null || trailing == null);

  static const _verticalInset = BullSpacing.sm - BullSizes.borderHairline;
  static const _horizontalInset = BullSpacing.md;
  static const _labelGap = BullSpacing.xxs;
  static const _leadingGlyphSize = 20.0;

  static ({double top, double labelHeight, double lineHeight}) _contentLayout(
    BuildContext context, {
    required String? caption,
    required TextStyle captionStyle,
    required TextStyle valueStyle,
    required double width,
    required double minHeight,
  }) {
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      )..layout(maxWidth: math.max(0, width));
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final labelHeight = caption == null
        ? 0.0
        : measure(caption, captionStyle) + _labelGap;
    final lineHeight = measure('0', valueStyle);
    final top = math.max(
      _verticalInset,
      (minHeight - labelHeight - lineHeight) / 2,
    );
    return (top: top, labelHeight: labelHeight, lineHeight: lineHeight);
  }

  static double transferRowHeight(BuildContext context) {
    final type = context.bullType;
    double line(TextStyle style) {
      final measure = TextPainter(
        text: TextSpan(text: '0', style: style),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      )..layout();
      final height = measure.height;
      measure.dispose();
      return height;
    }

    final body = line(type.body);
    final wallet =
        math.max(body, BullAttachedCard.walletBadgeSize) +
        line(type.sectionLabel) +
        _labelGap +
        line(type.caption) +
        2 * BullSpacing.xs +
        2 * BullSizes.borderHairline;
    final destination =
        body + line(type.sectionLabel) + _labelGap + 2 * _verticalInset;
    return math.max(
      BullSizes.input,
      math.max(wallet, destination).ceilToDouble(),
    );
  }

  static Widget transferCard(
    BuildContext context, {
    required bool attachBottom,
    required Widget child,
  }) => BullAttachedCard(
    backgroundColor: context.bull.cardBackground,
    borderColor: context.bull.border,
    radius: context.bullShapes.input,
    attachBottom: attachBottom,
    child: child,
  );

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    child: Builder(
      builder: (context) => _build(context, Focus.of(context).hasFocus),
    ),
  );

  Widget _build(BuildContext context, bool hasEditorFocus) {
    final colors = context.bull;
    final idleOutline = BullFieldGroup.suppliesOutline(context)
        ? colors.transparent
        : colors.border;
    final label = this.label;
    final caption = label == null || label.trim().isEmpty
        ? null
        : label.toUpperCase();
    final muted = colors.textMuted;
    final mutedLuminance = muted.computeLuminance() + 0.05;
    double contrastAgainst(Color surface) {
      final luminance = surface.computeLuminance() + 0.05;
      return math.max(mutedLuminance, luminance) /
          math.min(mutedLuminance, luminance);
    }

    // Preserve readable muted placeholders in the light theme's disabled
    // fields without using real-value ink or changing the theme palette.
    final fill =
        background ??
        (shaded
            ? (hasMutedValue && contrastAgainst(colors.surfaceContainer) < 4.5
                  ? colors.background
                  : colors.surfaceContainer)
            : colors.cardBackground);
    final captionStyle = context.bullType.sectionLabel.copyWith(
      color: shaded && contrastAgainst(fill) < 4.5
          ? Color.lerp(muted, colors.text, 0.12) ?? colors.textSecondary
          : muted,
    );
    final radius = Radius.circular(context.bullShapes.input);
    final corners = attachTop
        ? BorderRadius.vertical(bottom: radius)
        : BorderRadius.all(radius);
    final editor = this.editor;
    final action = this.action;
    final trailing = this.trailing;
    final leading = this.leading;
    final value = child;
    final minHeight = attachTop ? transferRowHeight(context) : BullSizes.input;
    final accessory = action ?? trailing;
    final accessoryInset = accessory == null ? 0.0 : BullSizes.touchTarget;
    final stackedCaption = caption;
    if (editor != null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final endInset = _horizontalInset + accessoryInset;
          final nativeGap = Theme.of(context).useMaterial3
              ? BullSpacing.xxs
              : 0.0;
          final labelledLeading = leading != null && stackedCaption != null;
          final textStart = labelledLeading
              ? _horizontalInset + _leadingGlyphSize + BullSpacing.sm
              : _horizontalInset;
          // InputDecoration.constraints sizes the whole decorator, not the
          // painted box. Reserve enough space in its content even when a
          // helper or validation message contributes to the outer height.
          final (
            top: verticalInset,
            :labelHeight,
            :lineHeight,
          ) = _contentLayout(
            context,
            caption: stackedCaption,
            captionStyle: captionStyle,
            valueStyle: valueStyle ?? context.bullType.body,
            width: constraints.maxWidth - textStart - endInset,
            minHeight: minHeight,
          );
          final valueTop = verticalInset + labelHeight;
          final unit = this.unit;
          ({double width, double baseline}) measure(
            String text,
            TextStyle style,
          ) {
            final painter = TextPainter(
              text: TextSpan(text: text, style: style),
              textScaler: MediaQuery.textScalerOf(context),
              textDirection: Directionality.of(context),
              maxLines: 1,
            )..layout();
            final metrics = (
              width: painter.width,
              baseline: painter.computeDistanceToActualBaseline(
                TextBaseline.alphabetic,
              ),
            );
            painter.dispose();
            return metrics;
          }

          final actualValueStyle = valueStyle ?? context.bullType.body;
          final unitGap = unit == null
              ? 0.0
              : measure(' ', actualValueStyle).width;
          final unitMetrics = unit == null
              ? null
              : measure(inputUnitText(context, unit.text), unit.style);
          final unitWidth = unit == null
              ? 0.0
              : math.max(
                  unitMetrics?.width ?? 0,
                  unit.actionLabel == null ? 0.0 : BullSizes.touchTarget,
                );
          final unitTop =
              valueTop +
              (unitMetrics == null
                  ? 0.0
                  : measure('0', actualValueStyle).baseline -
                        unitMetrics.baseline);
          final unitActionTop = math.min(
            unitTop,
            math.max(minHeight, valueTop + lineHeight + verticalInset) -
                BullSizes.touchTarget,
          );
          final border = _InputOutline(
            borderRadius: corners,
            side: BorderSide(color: idleOutline),
            divider: action == null ? null : colors.outlineVariant,
            rtl: Directionality.of(context) == TextDirection.rtl,
          );
          final focusedBorder = border.copyWith(
            borderSide: BorderSide(
              color: colors.text,
              width: BullSizes.inputActiveOutline,
            ),
          );
          final errorBorder = border.copyWith(
            borderSide: BorderSide(
              color: colors.error,
              width: BullSizes.inputActiveOutline,
            ),
          );
          return Stack(
            children: [
              editor(
                context,
                InputDecoration(
                  filled: filled,
                  fillColor: fill,
                  isDense: true,
                  constraints: BoxConstraints(minHeight: minHeight),
                  contentPadding: EdgeInsetsDirectional.fromSTEB(
                    _horizontalInset,
                    verticalInset + labelHeight,
                    _horizontalInset + unitWidth + unitGap,
                    verticalInset,
                  ),
                  border: border,
                  enabledBorder: border,
                  disabledBorder: border,
                  focusedBorder: shaded ? border : focusedBorder,
                  errorBorder: errorBorder,
                  focusedErrorBorder: errorBorder,
                  errorText: error,
                  helperText: helper,
                  errorMaxLines: errorMaxLines,
                  helperMaxLines: 4,
                  prefixIcon: labelledLeading
                      ? Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: _horizontalInset,
                            ),
                            child: IconTheme.merge(
                              data: IconThemeData(
                                size: _leadingGlyphSize,
                                color: colors.textMuted,
                              ),
                              child: leading,
                            ),
                          ),
                        )
                      : leading,
                  prefixIconConstraints: labelledLeading
                      ? BoxConstraints.tightFor(width: textStart - nativeGap)
                      : null,
                  suffixIcon: accessory == null
                      ? null
                      : Padding(
                          padding: EdgeInsetsDirectional.only(
                            start: _horizontalInset - nativeGap + unitWidth,
                          ),
                          child: accessory,
                        ),
                  suffixIconConstraints: action == null
                      ? null
                      : BoxConstraints.tightFor(
                          width:
                              BullSizes.touchTarget +
                              _horizontalInset -
                              nativeGap +
                              unitWidth,
                        ),
                ),
              ),
              if (unit != null)
                PositionedDirectional(
                  start: math.max(
                    textStart,
                    math.min(
                      textStart +
                          measure(unit.value, actualValueStyle).width +
                          unitGap,
                      constraints.maxWidth - endInset - unitWidth,
                    ),
                  ),
                  top: unit.actionLabel == null ? unitTop : unitActionTop,
                  child: _InputFrameUnit(
                    unit: unit,
                    width: unitWidth,
                    valueInset: unit.actionLabel == null
                        ? 0
                        : unitTop - unitActionTop,
                  ),
                ),
              if (stackedCaption != null)
                PositionedDirectional(
                  start: textStart,
                  end: endInset,
                  top: verticalInset,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: _EditorCaption(
                        caption: stackedCaption,
                        style: captionStyle,
                        focused: !shaded && hasEditorFocus,
                        focusedColor: focusedBorder.borderSide.color,
                        errorColor: errorBorder.borderSide.color,
                        hasError: error != null,
                        editorStates: editorStates,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    }
    final status = error ?? helper;
    // Selector and dropdown focus lives on their surrounding tap target,
    // outside this frame, rather than on a text editor inside the frame.
    final textFocused = focused && hasEditorFocus && !shaded;
    final showFocusBorder = focused && !shaded;
    final outlineColor = error != null
        ? colors.error
        : showFocusBorder
        ? colors.text
        : idleOutline;
    final hasCaptionedLink =
        valueLink && stackedCaption != null && value != null;
    final verticalInset = hasCaptionedLink
        ? 0.0
        : valueLink
        ? BullSpacing.xs
        : contentVerticalInset ?? _verticalInset;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: corners,
            border: Border.all(
              color: outlineColor,
              width: error != null || showFocusBorder
                  ? BullSizes.inputActiveOutline
                  : BullSizes.borderHairline,
            ),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    _horizontalInset,
                    verticalInset,
                    _horizontalInset +
                        accessoryInset +
                        (action != null && trailing != null
                            ? BullSizes.touchTarget
                            : 0),
                    verticalInset,
                  ),
                  child: hasCaptionedLink
                      ? _LinkValue(
                          caption: stackedCaption,
                          style: captionStyle,
                          minHeight: minHeight,
                          child: value,
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (stackedCaption != null) ...[
                              ExcludeSemantics(
                                child: Text(
                                  stackedCaption,
                                  style: textFocused
                                      ? captionStyle.copyWith(
                                          color: outlineColor,
                                        )
                                      : captionStyle,
                                ),
                              ),
                              const Gap(_labelGap),
                            ],
                            if (value != null)
                              if (leading == null)
                                value
                              else
                                Row(
                                  children: [
                                    leading,
                                    const Gap(BullSpacing.xs),
                                    Expanded(child: value),
                                  ],
                                ),
                          ],
                        ),
                ),
                if (action != null)
                  PositionedDirectional(
                    top: BullSizes.borderHairline,
                    bottom: BullSizes.borderHairline,
                    end: BullSizes.touchTarget,
                    width: BullSizes.borderHairline,
                    child: IgnorePointer(
                      child: ColoredBox(color: colors.outlineVariant),
                    ),
                  ),
                if (action ?? trailing case final accessory?)
                  PositionedDirectional(
                    end: 0,
                    child: SizedBox.square(
                      dimension: BullSizes.touchTarget,
                      child: Center(child: accessory),
                    ),
                  ),
                if (action != null && trailing != null)
                  PositionedDirectional(
                    end: BullSizes.touchTarget,
                    child: SizedBox.square(
                      dimension: BullSizes.touchTarget,
                      child: Center(child: trailing),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (status != null) ...[
          const Gap(BullSpacing.xxs),
          Semantics(
            liveRegion: error != null,
            child: Text(
              status,
              style: context.bullType.caption.copyWith(
                color: error == null ? colors.textMuted : colors.error,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Lets the link align its ink with the editor without moving its hit area
/// outside the field.
final class InputFrameLinkAlignment extends InheritedWidget {
  final double vertical;

  const InputFrameLinkAlignment({required this.vertical, required super.child});

  static double? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<InputFrameLinkAlignment>()
      ?.vertical;

  @override
  bool updateShouldNotify(InputFrameLinkAlignment oldWidget) =>
      oldWidget.vertical != vertical;
}

final class _EditorCaption extends StatefulWidget {
  const _EditorCaption({
    required this.caption,
    required this.style,
    required this.focused,
    required this.focusedColor,
    required this.errorColor,
    required this.hasError,
    required this.editorStates,
  });

  final String caption;
  final TextStyle style;
  final bool focused;
  final Color focusedColor;
  final Color errorColor;
  final bool hasError;
  final WidgetStatesController? editorStates;

  @override
  State<_EditorCaption> createState() => _EditorCaptionState();
}

final class _EditorCaptionState extends State<_EditorCaption> {
  @override
  void initState() {
    super.initState();
    widget.editorStates?.addListener(_update);
  }

  @override
  void didUpdateWidget(_EditorCaption oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editorStates != widget.editorStates) {
      oldWidget.editorStates?.removeListener(_update);
      widget.editorStates?.addListener(_update);
    }
  }

  @override
  void dispose() {
    widget.editorStates?.removeListener(_update);
    super.dispose();
  }

  void _update() {
    // TextFormField can publish a validator result during its own build.
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      scheduler.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final states = widget.editorStates?.value;
    final focused =
        widget.focused && (states?.contains(WidgetState.focused) ?? true);
    final error =
        widget.hasError || (states?.contains(WidgetState.error) ?? false);
    return TweenAnimationBuilder<Color?>(
      // Keep in step with the native InputDecorator border transition.
      duration: const Duration(milliseconds: 167),
      curve: Curves.fastOutSlowIn,
      tween: ColorTween(
        end: !focused
            ? widget.style.color
            : error
            ? widget.errorColor
            : widget.focusedColor,
      ),
      builder: (context, color, _) =>
          Text(widget.caption, style: widget.style.copyWith(color: color)),
    );
  }
}

final class _LinkValue extends StatelessWidget {
  final String caption;
  final TextStyle style;
  final double minHeight;
  final Widget child;

  const _LinkValue({
    required this.caption,
    required this.style,
    required this.minHeight,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final (:top, :labelHeight, :lineHeight) = InputFrame._contentLayout(
        context,
        caption: caption,
        captionStyle: style,
        valueStyle: context.bullType.body,
        width: constraints.maxWidth,
        minHeight: minHeight,
      );
      final valueTop = top + labelHeight;
      final height = math.max(
        minHeight,
        valueTop + lineHeight + InputFrame._verticalInset,
      );
      final spare = math.max(0.0, BullSizes.touchTarget - lineHeight);
      final linkTop = math.min(
        valueTop - spare / 2,
        height - math.max(BullSizes.touchTarget, lineHeight),
      );
      return Stack(
        clipBehavior: Clip.none,
        children: [
          SizedBox(width: double.infinity, height: height),
          PositionedDirectional(
            top: linkTop,
            start: 0,
            end: 0,
            child: InputFrameLinkAlignment(
              vertical: spare == 0 ? 0 : 2 * (valueTop - linkTop) / spare - 1,
              child: child,
            ),
          ),
          PositionedDirectional(
            top: top,
            start: 0,
            end: 0,
            child: IgnorePointer(
              child: ExcludeSemantics(child: Text(caption, style: style)),
            ),
          ),
        ],
      );
    },
  );
}

final class _InputFrameUnit extends StatelessWidget {
  final InputFrameUnit unit;
  final double width;
  final double valueInset;

  const _InputFrameUnit({
    required this.unit,
    required this.width,
    required this.valueInset,
  });

  @override
  Widget build(BuildContext context) {
    final label = unit.actionLabel;
    final text = Text(
      inputUnitText(context, unit.text),
      style: unit.style,
      semanticsLabel: unit.text,
    );
    if (label == null) return text;
    return TextFieldTapRegion(
      child: Semantics(
        button: true,
        enabled: unit.onTap != null,
        label: label,
        value: unit.text,
        onTap: unit.onTap,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          child: InkWell(
            onTap: unit.onTap,
            child: SizedBox(
              width: width,
              height: BullSizes.touchTarget,
              child: Padding(
                padding: EdgeInsets.only(top: valueInset),
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws the action separator as part of the input outline, including when
/// the editor spans multiple lines. The separator is not a control.
final class _InputOutline extends OutlineInputBorder {
  final Color? divider;
  final bool rtl;

  const _InputOutline({
    required super.borderRadius,
    required BorderSide side,
    required this.divider,
    required this.rtl,
  }) : super(borderSide: side, gapPadding: 0);

  // We paint an outline, but do not use the native floating-label layout.
  // That layout can clamp a top-aligned editor to the centre when a caption
  // needs more space above the value than below it.
  @override
  bool get isOutline => false;

  @override
  _InputOutline copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) => _InputOutline(
    borderRadius: borderRadius ?? this.borderRadius,
    side: borderSide ?? this.borderSide,
    divider: divider,
    rtl: rtl,
  );

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) {
    super.paint(canvas, rect, textDirection: textDirection);
    final color = divider;
    if (color == null || rect.width <= BullSizes.touchTarget) return;
    final x = rtl
        ? rect.left + BullSizes.touchTarget
        : rect.right - BullSizes.touchTarget;
    canvas.drawLine(
      Offset(x, rect.top + borderSide.width),
      Offset(x, rect.bottom - borderSide.width),
      Paint()
        ..color = color
        ..strokeWidth = BullSizes.borderHairline,
    );
  }
}
