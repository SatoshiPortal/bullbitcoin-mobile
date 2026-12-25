import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        EdgeInsetsDirectional,
        InkWell,
        Material,
        MaterialLocalizations,
        MaterialType;

import '../generated/l10n/swap_localizations.dart';

class SwapAdvancedOptionsContent extends StatelessWidget {
  final bool rbfEnabled;
  final ValueChanged<bool> onRbfChanged;
  final VoidCallback onSelectCoins;
  final VoidCallback onClose;

  const SwapAdvancedOptionsContent({
    super.key,
    required this.rbfEnabled,
    required this.onRbfChanged,
    required this.onSelectCoins,
    required this.onClose,
  });

  static Future<void> show(BuildContext context, Widget content) =>
      BullBottomSheet.show<void>(context: context, child: content);

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final copy = SwapLocalizations.of(context);

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    child: Text(
                      copy.sendAdvancedOptions,
                      style: type.sheetTitle,
                    ),
                  ),
                ),
                BullInlineIconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: onClose,
                  icon: const BullGlyph(BullGlyphShape.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _OptionRow(
                  label: copy.sendReplaceByFeeActivated,
                  toggled: rbfEnabled,
                  onTap: () => onRbfChanged(!rbfEnabled),
                  trailing: BullSwitch(
                    value: rbfEnabled,
                    onChanged: onRbfChanged,
                  ),
                ),
                _OptionRow(
                  label: copy.sendSelectCoinsManually,
                  onTap: onSelectCoins,
                  trailing: BullIcon(
                    BullIcons.chevronRight,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const Gap(BullSpacing.lg),
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.onTap,
    required this.trailing,
    this.toggled,
  });

  final String label;
  final VoidCallback onTap;
  final Widget trailing;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      button: toggled == null,
      toggled: toggled,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.outlineVariant)),
            ),
            constraints: const BoxConstraints(minHeight: BullSizes.row),
            padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: context.bullType.body.copyWith(
                      fontWeight: FontWeight.w500,
                      color: colors.text,
                    ),
                  ),
                ),
                trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
