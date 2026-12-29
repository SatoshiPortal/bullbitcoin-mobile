import 'dart:async';
import 'dart:math' as math;

import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// A full address in even groups of four characters (prototype `.addr`):
/// every row is full except the last. The characters a person should compare
/// are underlined in the accent colour: the first and last six after the
/// network prefix, and six in the middle. Lookalike addresses copy only the
/// ends, and the prefix is the same for every address of a network.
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
  static const _checkLength = 6;

  /// The address split into groups of four, without whitespace.
  static List<String> groups(String address) {
    final clean = address.replaceAll(RegExp(r'\s+'), '');
    return [
      for (var i = 0; i < clean.length; i += _groupSize)
        clean.substring(i, math.min(i + _groupSize, clean.length)),
    ];
  }

  /// The positions, in the address without whitespace, of the characters to
  /// compare: six after the network prefix, six in the middle, the last six.
  static Set<int> checkedPositions(String address) {
    final clean = address.replaceAll(RegExp(r'\s+'), '');
    final start = _prefixLength(clean);
    final body = clean.length - start;
    if (body <= _checkLength * 3) {
      return {for (var i = start; i < clean.length; i++) i};
    }
    final middle = start + (body - _checkLength) ~/ 2;
    return {
      for (var i = 0; i < _checkLength; i++) ...{
        start + i,
        middle + i,
        clean.length - _checkLength + i,
      },
    };
  }

  /// Bech32 and blech32 addresses share their network part and witness
  /// version; base58 addresses share their leading version character.
  static int _prefixLength(String address) {
    final lower = address.toLowerCase();
    final separator = lower.lastIndexOf('1');
    if (separator > 0 &&
        _segwitNetworks.contains(lower.substring(0, separator)) &&
        separator + 2 < address.length) {
      return separator + 2;
    }
    return address.isEmpty ? 0 : 1;
  }

  static const _segwitNetworks = {
    'bc',
    'tb',
    'bcrt',
    'lq',
    'tlq',
    'el',
    'ex',
    'tex',
    'ert',
    'sp',
    'tsp',
    'sprt',
  };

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
    final checked = base.copyWith(color: context.bull.primaryText);
    final positions = checkedPositions(address);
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
                        child: Text.rich(
                          TextSpan(
                            children: [
                              for (final (offset, character)
                                  in parts[index].split('').indexed)
                                TextSpan(
                                  text: character,
                                  style:
                                      positions.contains(
                                        index * _groupSize + offset,
                                      )
                                      ? checked
                                      : base,
                                ),
                            ],
                          ),
                          // Characters of an address never reflow.
                          softWrap: false,
                          textScaler: scaler,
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

/// A tappable card holding a [BullAddressGrid] and a copy icon (prototype
/// `.addrtap`). A tap copies through [onCopy]; the icon briefly turns into a
/// check so the person sees it worked. With [onOpen], a tap opens the
/// address and its actions instead, as transaction details do, and a long
/// press copies.
class BullAddressCard extends StatefulWidget {
  const BullAddressCard({
    super.key,
    required this.address,
    required this.label,
    required this.copyLabel,
    required this.onCopy,
    this.child,
    this.onLongPress,
    this.onOpen,
    this.openLabel,
  }) : assert((onOpen == null) == (openLabel == null));

  final String address;

  /// What the card holds (Address, Invoice), announced with the address.
  final String label;

  /// Translated name of the tap action (Copy), announced as its hint.
  final String copyLabel;
  final VoidCallback? onCopy;
  final VoidCallback? onLongPress;

  /// Opens the address instead of copying on tap; [openLabel] names the
  /// tap and a long press copies instead.
  final VoidCallback? onOpen;
  final String? openLabel;

  /// Replaces the grid, for a value that is not an address (an invoice).
  final Widget? child;

  @override
  State<BullAddressCard> createState() => _BullAddressCardState();
}

class _BullAddressCardState extends State<BullAddressCard> {
  Timer? _reset;
  bool _copied = false;

  VoidCallback? get _onTap =>
      widget.onOpen ?? (widget.onCopy == null ? null : _copy);

  VoidCallback? get _onLongPress => widget.onOpen == null
      ? widget.onLongPress
      : (widget.onCopy == null ? null : _copy);

  void _copy() {
    final onCopy = widget.onCopy;
    if (onCopy == null) return;
    onCopy();
    _reset?.cancel();
    setState(() => _copied = true);
    _reset = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.card);
    return Semantics(
      container: true,
      button: true,
      label: widget.label,
      value: widget.address,
      onTapHint: widget.openLabel ?? widget.copyLabel,
      onTap: _onTap,
      onLongPressHint: widget.onOpen == null ? null : widget.copyLabel,
      onLongPress: _onLongPress,
      excludeSemantics: true,
      child: Material(
        color: colors.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: colors.outline),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: _onTap,
          onLongPress: _onLongPress,
          child: Padding(
            // A slim copy column, so a Bitcoin address fits on two rows.
            padding: EdgeInsetsDirectional.fromSTEB(
              14,
              12,
              widget.onOpen == null ? 2 : 14,
              12,
            ),
            child: Row(
              children: [
                Expanded(
                  child:
                      widget.child ??
                      BullAddressGrid(
                        widget.address,
                        alignment: CrossAxisAlignment.start,
                      ),
                ),
                // A card that opens its sheet shows only the address.
                if (widget.onOpen == null)
                  SizedBox.square(
                    dimension: 36,
                    child: Center(
                      child: BullIcon(
                        _copied ? BullIcons.check : BullIcons.contentCopy,
                        size: 20,
                        color: _copied ? colors.success : colors.text,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
