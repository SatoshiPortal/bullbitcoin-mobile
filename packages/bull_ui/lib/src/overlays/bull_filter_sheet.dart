import 'package:bull_ui/generated/l10n/bull_ui_localizations.dart';
import 'package:bull_ui/src/buttons/bull_button.dart';
import 'package:bull_ui/src/controls/bull_segmented.dart';
import 'package:bull_ui/src/data_display/bull_section_header.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/overlays/bull_bottom_sheet.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// The action that opens a screen's [BullFilterSheet], with a dot while a
/// filter is [active].
class BullFilterButton extends StatelessWidget {
  const BullFilterButton({
    super.key,
    this.tooltip,
    required this.active,
    required this.onPressed,
  });

  /// Defaults to the localized "Filters".
  final String? tooltip;
  final bool active;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final label = tooltip ?? BullUiLocalizations.of(context).filters;
    return Semantics(
      button: true,
      label: label,
      enabled: onPressed != null,
      selected: active,
      onTap: onPressed,
      excludeSemantics: true,
      child: Stack(
        children: [
          IconButton(
            icon: const BullIcon(BullIcons.tune),
            color: colors.text,
            tooltip: label,
            onPressed: onPressed,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(BullSizes.touchTarget),
              padding: const EdgeInsets.all(12),
              disabledForegroundColor: colors.outline,
            ),
          ),
          if (active)
            PositionedDirectional(
              end: 6,
              top: 6,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 8),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The filters of a list: groups of options that apply as they are tapped,
/// and one Reset.
class BullFilterSheet extends StatelessWidget {
  const BullFilterSheet({
    super.key,
    this.title,
    required this.groups,
    required this.onReset,
  });

  /// Defaults to the localized "Filters".
  final String? title;

  /// Usually [BullFilterGroup]s.
  final List<Widget> groups;

  /// Null while no filter is active.
  final VoidCallback? onReset;

  /// Opens the sheet over [selection]. Every change is reported at once
  /// through [onChanged], and the sheet stays open.
  static Future<void> show<T>({
    required BuildContext context,
    String? title,
    required T selection,
    required bool Function(T selection) isActive,
    required T Function(T selection) clear,
    required ValueChanged<T> onChanged,
    required List<Widget> Function(T selection, ValueChanged<T> select) groups,
  }) {
    var current = selection;
    return BullBottomSheet.show<void>(
      context: context,
      child: StatefulBuilder(
        builder: (context, setState) {
          void select(T next) {
            setState(() => current = next);
            onChanged(next);
          }

          return BullFilterSheet(
            title: title,
            groups: groups(current, select),
            onReset: isActive(current) ? () => select(clear(current)) : null,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          BullSpacing.md,
          BullSpacing.sm,
          BullSpacing.md,
          BullSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              namesRoute: true,
              child: Text(
                title ?? loc.filters,
                style: context.bullType.sheetTitle.copyWith(
                  color: context.bull.text,
                ),
              ),
            ),
            ...groups,
            const Gap(BullSpacing.md),
            BullButton.secondary(
              label: loc.filtersReset,
              onPressed: onReset,
              height: BullSizes.touchTarget,
              wrapLabel: true,
            ),
          ],
        ),
      ),
    );
  }
}

typedef _Option = ({String label, bool selected, VoidCallback onTap});

/// One titled group of options in a [BullFilterSheet].
class BullFilterGroup<T> extends StatelessWidget {
  /// Exactly one of [options] is selected.
  BullFilterGroup.single({
    super.key,
    this.title,
    required T selected,
    required Map<T, String> options,
    required ValueChanged<T> onChanged,
  }) : _options = [
         for (final MapEntry(key: value, value: label) in options.entries)
           (
             label: label,
             selected: value == selected,
             onTap: () {
               if (value != selected) onChanged(value);
             },
           ),
       ],
       _exclusive = true,
       _showAll = false,
       _isAll = false,
       _onAll = null;

  /// Any of [options] can be selected; none selected means all of them. With
  /// [showAll] an "All" option comes first and clears the selection.
  BullFilterGroup.multi({
    super.key,
    this.title,
    required Set<T> selected,
    required Map<T, String> options,
    required ValueChanged<Set<T>> onChanged,
    this._showAll = false,
  }) : _options = [
         for (final MapEntry(key: value, value: label) in options.entries)
           (
             label: label,
             selected: selected.contains(value),
             onTap: () => onChanged(
               selected.contains(value)
                   ? selected.difference({value})
                   : {...selected, value},
             ),
           ),
       ],
       _exclusive = false,
       _isAll = selected.isEmpty,
       _onAll = selected.isEmpty ? null : (() => onChanged(<T>{}));

  final String? title;
  final List<_Option> _options;
  final bool _exclusive;
  final bool _showAll;
  final bool _isAll;
  final VoidCallback? _onAll;

  static const _maxPerRow = 4;

  @override
  Widget build(BuildContext context) {
    final options = [
      if (_showAll)
        (
          label: BullUiLocalizations.of(context).filtersAll,
          selected: _isAll,
          onTap: _onAll ?? () {},
        ),
      ..._options,
    ];
    if (options.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?)
          BullSectionHeader(title: title)
        else
          const Gap(BullSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) =>
              _rows(context, options, constraints.maxWidth),
        ),
      ],
    );
  }

  /// Equal segments, as many per row as keep every label on one line.
  Widget _rows(BuildContext context, List<_Option> options, double width) {
    final style = context.bullType.caption.copyWith(
      fontWeight: FontWeight.w500,
    );
    var widest = 0.0;
    for (final option in options) {
      final painter = TextPainter(
        text: TextSpan(text: option.label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    int rowsFor(int perRow) => (options.length + perRow - 1) ~/ perRow;
    var rowCount = options.length;
    for (var perRow = _maxPerRow; perRow > 1; perRow--) {
      final rows = rowsFor(perRow);
      final longest = (options.length + rows - 1) ~/ rows;
      if (BullMultiSegmented.labelWidth(width, longest) >= widest) {
        rowCount = rows;
        break;
      }
    }

    final baseSize = options.length ~/ rowCount;
    final remainder = options.length % rowCount;
    final rows = <Widget>[];
    var offset = 0;
    for (var row = 0; row < rowCount; row++) {
      final start = offset;
      final end = offset += baseSize + (row < remainder ? 1 : 0);
      if (row > 0) rows.add(const Gap(BullSpacing.xxs));
      rows.add(
        BullMultiSegmented(
          items: {for (var i = start; i < end; i++) '$i'},
          selectedValues: {
            for (var i = start; i < end; i++)
              if (options[i].selected) '$i',
          },
          onToggled: (id) => options[int.parse(id)].onTap(),
          labelBuilder: (id) => options[int.parse(id)].label,
          labelStyle: style,
          height: BullSizes.touchTarget,
          fitLabels: true,
          exclusive: _exclusive,
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}
