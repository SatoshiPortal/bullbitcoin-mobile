import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// A full address in even groups of four characters (prototype `.addr`):
/// every row is full except the last, and the first and last groups are in
/// the accent colour so the ends a person compares stand out.
///
/// It only displays: copying and opening belong to the caller.
class BullAddressGrid extends StatelessWidget {
  const BullAddressGrid(
    this.address, {
    super.key,
    this.maxColumns = 6,
    this.alignment = CrossAxisAlignment.center,
    this.compact = false,
  });

  final String address;

  /// Groups per row when the width allows it.
  final int maxColumns;

  /// [CrossAxisAlignment.center] centres the block; start aligns it left.
  final CrossAxisAlignment alignment;

  /// True draws at caption size, for a secondary identifier.
  final bool compact;

  static const _groupSize = 4;
  static const _columnGap = 10.0;

  /// The address split into groups of four, without whitespace.
  static List<String> groups(String address) {
    final clean = address.replaceAll(RegExp(r'\s+'), '');
    return [
      for (var i = 0; i < clean.length; i += _groupSize)
        clean.substring(i, math.min(i + _groupSize, clean.length)),
    ];
  }

  /// The monospaced style the grid draws with.
  static TextStyle style(BuildContext context, {bool compact = false}) =>
      (compact ? context.bullType.caption : context.bullType.body).copyWith(
        fontFamily: 'monospace',
        fontFamilyFallback: const ['Menlo', 'Courier New', 'Courier'],
        height: 1.7,
        letterSpacing: 0.5,
        color: context.bull.text,
      );

  @override
  Widget build(BuildContext context) {
    final parts = groups(address);
    if (parts.isEmpty) return const SizedBox.shrink();
    final base = style(context, compact: compact);
    final accent = base.copyWith(
      color: context.bull.primaryText,
      fontWeight: FontWeight.w600,
    );
    return Semantics(
      label: address,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scaler = MediaQuery.textScalerOf(context)
              .clamp(maxScaleFactor: 1.6);
          final painter = TextPainter(
            text: TextSpan(text: 'WWWW', style: base),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout();
          final groupWidth = painter.width;
          painter.dispose();
          var columns = math.min(maxColumns, parts.length);
          if (constraints.hasBoundedWidth) {
            final fit =
                ((constraints.maxWidth + _columnGap) /
                        (groupWidth + _columnGap))
                    .floor();
            columns = math.max(1, math.min(columns, fit));
          }
          final rows = <List<int>>[];
          for (var i = 0; i < parts.length; i += columns) {
            rows.add([
              for (var j = i; j < math.min(i + columns, parts.length); j++) j,
            ]);
          }
          final block = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final row in rows)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final index in row) ...[
                      if (index != row.first) const SizedBox(width: _columnGap),
                      SizedBox(
                        width: groupWidth,
                        child: Text(
                          parts[index],
                          // Characters of an address never reflow.
                          softWrap: false,
                          textScaler: scaler,
                          style: index == 0 || index == parts.length - 1
                              ? accent
                              : base,
                        ),
                      ),
                    ],
                  ],
                ),
            ],
          );
          return Align(
            alignment: alignment == CrossAxisAlignment.start
                ? AlignmentDirectional.centerStart
                : Alignment.center,
            child: block,
          );
        },
      ),
    );
  }
}
