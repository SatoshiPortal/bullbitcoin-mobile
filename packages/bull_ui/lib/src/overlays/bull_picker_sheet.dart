import 'package:material_ui/material_ui.dart';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../inputs/bull_picker_item.dart';
import '../layout/gap.dart';
import '../theme/bull_glyph.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_bottom_sheet.dart';

/// Opens [items] as a [BullPickerSheet] titled [title] and returns the index
/// of the picked one: the one picker of the app, for a language, a currency
/// or any other short list. A disabled item shows why under its label.
Future<int?> showBullPickerItemsSheet<T>({
  required BuildContext context,
  required String title,
  required List<BullPickerItem<T>> items,
  required T? value,
}) => BullBottomSheet.show<int>(
  context: context,
  child: BullPickerSheet<int>(
    title: title,
    options: [for (var i = 0; i < items.length; i++) i],
    isSelected: (i) => items[i].checked ?? items[i].value == value,
    label: (i) => items[i].label,
    subtitle: (i) => items[i].enabled
        ? items[i].subtitle
        : items[i].disabledReason ?? items[i].subtitle,
    leading: (i) => items[i].leading,
    isEnabled: (i) => items[i].enabled,
  ),
);

/// Generic single-selection sheet (prototype `w-lang`): a Bebas sheet title,
/// then hairline-separated rows with a red check on the selected one.
/// By default picking pops the route with the option; [onSelected] can map it.
class BullPickerSheet<T> extends StatelessWidget {
  const BullPickerSheet({
    super.key,
    required this.title,
    required this.options,
    required this.isSelected,
    required this.label,
    this.subtitle,
    this.leading,
    this.isEnabled,
    this.onSelected,
    this.onClose,
  });

  final String title;
  final List<T> options;
  final bool Function(T) isSelected;
  final String Function(T) label;
  final String? Function(T)? subtitle;

  /// An icon before the label, such as a wallet's coin.
  final Widget? Function(T)? leading;
  final bool Function(T)? isEnabled;
  final void Function(BuildContext, T)? onSelected;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.8,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: BullSpacing.page,
            end: BullSpacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: context.bullType.sheetTitle),
                ),
              ),
              IconButton(
                tooltip: BullUiLocalizations.of(context).pickerClose,
                onPressed: onClose ?? () => Navigator.pop(context),
                icon: const BullGlyph(BullGlyphShape.close),
              ),
            ],
          ),
        ),
        Flexible(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (_, index) {
              final option = options[index];
              return BullPickerRow(
                label: label(option),
                subtitle: subtitle?.call(option),
                leading: leading?.call(option),
                selected: isSelected(option),
                onPressed: isEnabled?.call(option) == false
                    ? null
                    : () {
                        final callback = onSelected;
                        if (callback != null) {
                          callback(context, option);
                        } else {
                          Navigator.pop(context, option);
                        }
                      },
              );
            },
          ),
        ),
        const Gap(BullSpacing.lg),
      ],
    ),
  );
}

/// A single exclusive choice, using the same selected fill as BullSegmented.
class BullPickerRow extends StatelessWidget {
  const BullPickerRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.subtitle,
    this.leading,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onPressed;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      enabled: onPressed != null,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPressed,
          child: Container(
            constraints: const BoxConstraints(minHeight: BullSizes.rowCompact),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.outlineVariant)),
            ),
            padding: const EdgeInsets.symmetric(
              vertical: BullSpacing.sm + BullSpacing.xs,
            ),
            child: Row(
              children: [
                if (leading case final widget?) ...[
                  widget,
                  const Gap(BullSpacing.sm + BullSpacing.xs),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: context.bullType.body.copyWith(
                          color: onPressed == null
                              ? colors.textMuted
                              : colors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle case final text?)
                        Text(
                          text,
                          style: context.bullType.caption.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                if (selected)
                  BullGlyph(
                    BullGlyphShape.check,
                    size: 20,
                    color: colors.primaryText,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
