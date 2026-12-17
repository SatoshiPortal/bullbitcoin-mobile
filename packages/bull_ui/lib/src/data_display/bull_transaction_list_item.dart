import 'package:bull_ui/src/data_display/bull_amount.dart';
import 'package:bull_ui/src/data_display/bull_text.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Everything [BullTransactionListItem] needs to render one row, already resolved.
///
/// A feature builds one from its own entry type, so this file stays free of
/// feature imports.
class BullTransactionListItemData {
  final IconData icon;
  final Color iconBackgroundColor;
  final Color iconBorderColor;
  final Widget amount;

  /// Label chips the caller already built, so the row needs no label types.
  final List<Widget> labels;
  final String networkLabel;
  final Color networkColor;
  final Widget status;
  final VoidCallback onTap;

  const BullTransactionListItemData({
    required this.icon,
    required this.iconBackgroundColor,
    required this.iconBorderColor,
    required this.amount,
    required this.labels,
    required this.networkLabel,
    required this.networkColor,
    required this.status,
    required this.onTap,
  });
}

/// One transaction-like row, rendered from resolved props only.
class BullTransactionListItem extends StatelessWidget {
  final BullTransactionListItemData data;

  const BullTransactionListItem(this.data, {super.key});

  /// Without a note: one line, the network chip and the status stacked at
  /// the end, everything centred on the amount.
  Widget _compactRow(BuildContext context) => _TransactionRowLayout(
    noteLineOverlap: null,
    children: [
      _directionIcon(context),
      Column(
        mainAxisSize: .min,
        crossAxisAlignment: .end,
        children: [_networkChip(context), const Gap(4.0), data.status],
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: data.amount,
      ),
    ],
  );

  /// With a note: two lines, the amount beside the network chip, then the
  /// notes beside the status, so a note sits level with the date and its
  /// check mark.
  Widget _amountLine(BuildContext context) => Row(
    children: [
      Expanded(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: data.amount,
        ),
      ),
      const Gap(8.0),
      _networkChip(context),
    ],
  );

  Widget _noteLine() => Row(
    children: [
      Expanded(
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: data.labels,
        ),
      ),
      const Gap(8.0),
      data.status,
    ],
  );

  /// As tall as a label chip (a 16 dp caption line plus 6 dp padding matches
  /// its 20 dp label line plus 4 dp), with lighter text so the filled
  /// network colour does not outweigh the notes.
  Widget _networkChip(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 6.0),
    decoration: BoxDecoration(
      color: data.networkColor,
      borderRadius: BorderRadius.circular(context.bullShapes.chip),
    ),
    child: BullText(
      data.networkLabel,
      style: context.bullType.caption.copyWith(color: context.bull.onSurface),
    ),
  );

  /// How far the note line moves up into a tappable amount's 48 dp target:
  /// half the space left below its body-sized line, so a little stays
  /// between the amount and the note. About 6 dp at normal text size, and
  /// nothing once the scaled line fills the target (from about 2×).
  static double _noteOverlap(BuildContext context) {
    final body = context.bullType.body;
    const standard = BullTypography.standard;
    final fontSize = body.fontSize ?? standard.body.fontSize;
    final height = body.height ?? standard.body.height;
    if (fontSize == null || height == null) return 0;
    final line = MediaQuery.textScalerOf(context).scale(fontSize) * height;
    final spare = kMinInteractiveDimension - line;
    return spare > 0 ? spare / 4 : 0.0;
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: InkWell(
        onTap: data.onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8.0),
          padding: const EdgeInsets.all(16.0),
          decoration: BoxDecoration(
            color: context.bull.surface,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
            boxShadow: const [],
          ),
          child: data.labels.isEmpty
              ? _compactRow(context)
              : _TransactionRowLayout(
                  // A tappable amount fills a 48 dp target that leaves empty
                  // space below its one-line text; the note line moves up
                  // into it.
                  noteLineOverlap: switch (data.amount) {
                    BullAmount(interactive: true) => _noteOverlap(context),
                    _ => -4.0,
                  },
                  children: [
                    _directionIcon(context),
                    _noteLine(),
                    // Last, so it paints over the note line and the amount's
                    // tap target wins hit tests where they overlap.
                    _amountLine(context),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _directionIcon(BuildContext context) => Container(
    padding: const EdgeInsets.all(8.0),
    decoration: BoxDecoration(
      color: data.iconBackgroundColor,
      border: Border.all(color: data.iconBorderColor),
      borderRadius: BorderRadius.circular(context.bullShapes.card),
    ),
    child: Icon(data.icon, color: context.bull.onSurface),
  );
}

/// One status line with an optional trailing icon.
class BullTransactionStatusRow extends StatelessWidget {
  const BullTransactionStatusRow({
    required this.label,
    this.icon,
    this.iconColor,
    this.textColor,
    this.decoration,
  });

  final String label;
  final IconData? icon;
  final Color? iconColor;
  final Color? textColor;
  final TextDecoration? decoration;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: .min,
      children: [
        Flexible(
          child: BullText(
            label,
            style: context.bullType.caption.copyWith(
              color: textColor ?? context.bull.textMuted,
              decoration: decoration,
            ),
          ),
        ),
        if (icon != null) ...[
          const Gap(4.0),
          Icon(icon, size: 12.0, color: iconColor ?? context.bull.success),
        ],
      ],
    );
  }
}

/// Lays out `[icon, noteOrStatus, amount]`. With an overlap, the note line
/// starts [noteLineOverlap] above the amount line's bottom. Without one, the
/// status and amount share the same line, centred beside the icon.
///
/// The icon centres halfway between the centres of the amount line and the
/// note line. Placing it from the measured lines keeps it centred at any
/// text scale.
class _TransactionRowLayout extends MultiChildRenderObjectWidget {
  final double? noteLineOverlap;

  const _TransactionRowLayout({
    required this.noteLineOverlap,
    required super.children,
  }) : assert(children.length == 3);

  @override
  _RenderTransactionRow createRenderObject(BuildContext context) =>
      _RenderTransactionRow(
        noteLineOverlap: noteLineOverlap,
        textDirection: Directionality.of(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTransactionRow renderObject,
  ) {
    renderObject
      ..noteLineOverlap = noteLineOverlap
      ..textDirection = Directionality.of(context);
  }
}

class _TransactionRowParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderTransactionRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TransactionRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TransactionRowParentData> {
  double? _noteLineOverlap;
  TextDirection _textDirection;

  _RenderTransactionRow({
    required this._noteLineOverlap,
    required this._textDirection,
  });

  static const double _iconGap = 16.0;
  static const double _statusGap = 8.0;

  set noteLineOverlap(double? value) {
    if (value == _noteLineOverlap) return;
    _noteLineOverlap = value;
    markNeedsLayout();
  }

  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TransactionRowParentData) {
      child.parentData = _TransactionRowParentData();
    }
  }

  (RenderBox, RenderBox, RenderBox)? get _slots {
    final icon = firstChild;
    final note = icon == null ? null : childAfter(icon);
    final amount = note == null ? null : childAfter(note);
    if (icon == null || note == null || amount == null) return null;
    return (icon, note, amount);
  }

  /// Sizes the three children with [layoutChild] and returns the row's size
  /// and each child's offset as `(icon, amount, note)`; shared by the real
  /// and the dry layout so both always agree.
  (Size, Offset, Offset, Offset) _computeLayout(
    BoxConstraints constraints,
    (RenderBox, RenderBox, RenderBox) slots,
    ChildLayouter layoutChild,
  ) {
    final overlap = _noteLineOverlap;
    if (overlap == null) return _compactLayout(constraints, slots, layoutChild);
    final (icon, note, amount) = slots;
    final width = constraints.maxWidth;
    final iconSize = layoutChild(
      icon,
      BoxConstraints.loose(Size(width, double.infinity)),
    );
    final linesWidth = (width - iconSize.width - _iconGap).clamp(
      0.0,
      double.infinity,
    );
    final lineConstraints = BoxConstraints.tightFor(width: linesWidth);
    final amountSize = layoutChild(amount, lineConstraints);
    final noteSize = layoutChild(note, lineConstraints);

    final amountCentre = amountSize.height / 2;
    var noteTop = amountSize.height - overlap;
    final anchor = (amountCentre + noteTop + noteSize.height / 2) / 2;
    var iconTop = anchor - iconSize.height / 2;
    // An icon taller than the lines pushes the lines down, never off the top.
    final shift = iconTop < 0 ? -iconTop : 0.0;
    iconTop += shift;
    final amountTop = shift;
    noteTop += shift;

    final ltr = _textDirection == TextDirection.ltr;
    final linesStart = ltr ? iconSize.width + _iconGap : 0.0;
    final iconStart = ltr ? 0.0 : width - iconSize.width;
    final height = [
      iconTop + iconSize.height,
      amountTop + amountSize.height,
      noteTop + noteSize.height,
    ].reduce((a, b) => a > b ? a : b);
    return (
      constraints.constrain(Size(width, height)),
      Offset(iconStart, iconTop),
      Offset(linesStart, amountTop),
      Offset(linesStart, noteTop),
    );
  }

  (Size, Offset, Offset, Offset) _compactLayout(
    BoxConstraints constraints,
    (RenderBox, RenderBox, RenderBox) slots,
    ChildLayouter layoutChild,
  ) {
    final (icon, status, amount) = slots;
    final heightLimit = constraints.maxHeight;
    final loose = BoxConstraints(maxHeight: heightLimit);
    final iconSize = layoutChild(icon, loose);
    final amountNatural = layoutChild(amount, loose);
    var statusSize = layoutChild(status, loose);
    final width = constraints.constrainWidth(
      iconSize.width +
          _iconGap +
          amountNatural.width +
          _statusGap +
          statusSize.width,
    );
    final rowWidth = constraints.hasBoundedWidth ? constraints.maxWidth : width;
    final available = (rowWidth - iconSize.width - _iconGap - _statusGap).clamp(
      0.0,
      rowWidth,
    );
    if (amountNatural.width + statusSize.width > available) {
      // Reserve the amount's natural width when practical. If it alone is
      // wide, let both children wrap rather than squashing either to zero.
      final reserved = amountNatural.width.clamp(0.0, available / 2);
      final maxStatusWidth = available - reserved;
      if (statusSize.width > maxStatusWidth) {
        statusSize = layoutChild(
          status,
          loose.copyWith(maxWidth: maxStatusWidth),
        );
      }
    }
    final amountSize = layoutChild(
      amount,
      BoxConstraints.tightFor(
        width: (available - statusSize.width).clamp(0.0, available),
      ).copyWith(maxHeight: heightLimit),
    );
    final height = constraints.constrainHeight(
      [
        iconSize.height,
        amountSize.height,
        statusSize.height,
      ].reduce((a, b) => a > b ? a : b),
    );
    final ltr = _textDirection == TextDirection.ltr;
    return (
      Size(rowWidth, height),
      Offset(
        ltr ? 0 : rowWidth - iconSize.width,
        (height - iconSize.height) / 2,
      ),
      Offset(
        ltr ? iconSize.width + _iconGap : statusSize.width + _statusGap,
        (height - amountSize.height) / 2,
      ),
      Offset(
        ltr ? rowWidth - statusSize.width : 0,
        (height - statusSize.height) / 2,
      ),
    );
  }

  @override
  void performLayout() {
    final slots = _slots;
    if (slots == null) {
      size = constraints.smallest;
      return;
    }
    final (rowSize, iconOffset, amountOffset, noteOffset) = _computeLayout(
      constraints,
      slots,
      ChildLayoutHelper.layoutChild,
    );
    final (icon, note, amount) = slots;
    _place(icon, iconOffset);
    _place(amount, amountOffset);
    _place(note, noteOffset);
    size = rowSize;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final slots = _slots;
    if (slots == null) return constraints.smallest;
    return _computeLayout(
      constraints,
      slots,
      ChildLayoutHelper.dryLayoutChild,
    ).$1;
  }

  double _heightFor(double width) => width.isFinite
      ? getDryLayout(BoxConstraints.tightFor(width: width)).height
      : 0.0;

  @override
  double computeMinIntrinsicHeight(double width) => _heightFor(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _heightFor(width);

  static void _place(RenderBox child, Offset offset) {
    if (child.parentData case final _TransactionRowParentData data) {
      data.offset = offset;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
