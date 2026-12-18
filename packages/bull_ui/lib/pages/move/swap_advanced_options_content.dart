import 'package:bull_ui/bull_ui.dart';

class SwapAdvancedOptionsContent extends StatelessWidget {
  final String title;
  final String closeTooltip;
  final String rbfLabel;
  final bool rbfEnabled;
  final ValueChanged<bool> onRbfChanged;
  final String selectCoinsLabel;
  final VoidCallback onSelectCoins;
  final VoidCallback onClose;

  const SwapAdvancedOptionsContent({
    super.key,
    required this.title,
    required this.closeTooltip,
    required this.rbfLabel,
    required this.rbfEnabled,
    required this.onRbfChanged,
    required this.selectCoinsLabel,
    required this.onSelectCoins,
    required this.onClose,
  });

  static Future<void> show(BuildContext context, Widget content) =>
      BullBottomSheet.show<void>(context: context, child: content);

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.md,
        BullSpacing.sm,
        BullSpacing.md,
        BullSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: BullSpacing.xxl),
              Expanded(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: context.bullType.subtitle,
                ),
              ),
              BullInlineIconButton(
                onPressed: onClose,
                tooltip: closeTooltip,
                icon: const BullIcon(BullIcons.close),
              ),
            ],
          ),
          const Gap(BullSpacing.md),
          Semantics(
            label: rbfLabel,
            toggled: rbfEnabled,
            excludeSemantics: true,
            onTap: () => onRbfChanged(!rbfEnabled),
            child: GestureDetector(
              onTap: () => onRbfChanged(!rbfEnabled),
              child: Container(
                color: context.bull.transparent,
                constraints: const BoxConstraints(minHeight: BullSpacing.xxl),
                padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(rbfLabel, style: context.bullType.body),
                    ),
                    BullSwitch(value: rbfEnabled, onChanged: onRbfChanged),
                  ],
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: selectCoinsLabel,
            excludeSemantics: true,
            onTap: onSelectCoins,
            child: GestureDetector(
              onTap: onSelectCoins,
              child: Container(
                color: context.bull.transparent,
                constraints: const BoxConstraints(minHeight: BullSpacing.xxl),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        selectCoinsLabel,
                        style: context.bullType.body,
                      ),
                    ),
                    const BullIcon(BullIcons.chevronRight),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
