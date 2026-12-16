import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppBar,
        Image,
        PreferredSize,
        Scaffold,
        ScrollViewKeyboardDismissBehavior,
        Size;

typedef AutoSwapFieldData = ({
  String label,
  String value,
  String unit,
  VoidCallback? onToggleUnit,
  String? error,
  String description,
  FocusNode? focusNode,
  ValueChanged<String> onChanged,
});

typedef AutoSwapWalletOption = ({String value, String label, bool isLiquid});

typedef AutoSwapWalletFieldData = ({
  String label,
  String? requiredLabel,
  String? value,
  List<AutoSwapWalletOption> items,
  String? hint,
  String? Function(String?)? validator,
  String description,
  bool descriptionIsError,
  ValueChanged<String> onChanged,
});

class AutoSwapSettingsPage extends StatelessWidget {
  final String title;
  final String doneLabel;
  final bool loading;
  final bool enabled;
  final String enabledLabel;
  final ValueChanged<bool> onEnabledChanged;
  final String? error;
  final AutoSwapFieldData targetBalance;
  final AutoSwapFieldData triggerBalance;
  final AutoSwapFieldData maximumFee;
  final AutoSwapWalletFieldData wallet;

  const AutoSwapSettingsPage({
    super.key,
    required this.title,
    required this.doneLabel,
    required this.loading,
    required this.enabled,
    required this.enabledLabel,
    required this.onEnabledChanged,
    this.error,
    required this.targetBalance,
    required this.triggerBalance,
    required this.maximumFee,
    required this.wallet,
  });

  Widget _buildField(BuildContext context, AutoSwapFieldData data) {
    final toggleUnit = data.onToggleUnit;
    final unitBadge = Container(
      padding: EdgeInsets.symmetric(
        horizontal: toggleUnit == null ? 12 : 6,
        vertical: 8,
      ),
      decoration: BoxDecoration(
        color: context.appColors.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.badge),
        border: Border.all(color: context.appColors.border),
      ),
      child: BullText(data.unit, style: context.bullType.body),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BullText(
          data.label,
          style: context.bullType.body
              .copyWith(fontWeight: FontWeight.w500)
              .copyWith(color: context.appColors.text),
        ),
        const Gap(8),
        Row(
          children: [
            Expanded(
              child: BullInputText(
                value: data.value,
                focusNode: data.focusNode,
                semanticLabel: data.label,
                onlyNumbers: true,
                rightIcon: toggleUnit == null ? null : unitBadge,
                rightDecoration: toggleUnit == null
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: BullSizes.touchTarget,
                          minHeight: BullSizes.touchTarget,
                        ),
                        child: Center(widthFactor: 1, child: unitBadge),
                      )
                    : null,
                onRightTap: toggleUnit,
                rightActionLabel: toggleUnit == null
                    ? null
                    : data.unit == 'BTC'
                    ? BullUiLocalizations.of(context).amountSwitchToSats
                    : BullUiLocalizations.of(context).amountSwitchToBtc,
                onChanged: enabled ? data.onChanged : (_) {},
              ),
            ),
          ],
        ),
        if (data.error case final message?) ...[
          const Gap(8),
          BullText(
            message,
            style: context.bullType.label
                .copyWith(fontWeight: FontWeight.w400)
                .copyWith(color: context.appColors.error),
          ),
        ],
        const Gap(4),
        BullText(
          data.description,
          style: context.bullType.caption.copyWith(
            color: context.appColors.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildWallet(BuildContext context, AutoSwapWalletFieldData data) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BullText(
                data.label,
                style: context.bullType.body
                    .copyWith(fontWeight: FontWeight.w500)
                    .copyWith(color: context.appColors.text),
              ),
              if (data.requiredLabel case final requiredText?) ...[
                const Gap(4),
                BullText(
                  requiredText,
                  style: context.bullType.body
                      .copyWith(fontWeight: FontWeight.w500)
                      .copyWith(color: context.appColors.error),
                ),
              ],
            ],
          ),
          const Gap(8),
          BullDropdown<String>(
            items: [
              for (final item in data.items)
                BullPickerItem(
                  value: item.value,
                  label: item.label,
                  leading: Image.asset(
                    item.isLiquid
                        ? 'assets/logos/liquid.png'
                        : 'assets/logos/bitcoin.png',
                    width: 20,
                    height: 20,
                  ),
                ),
            ],
            value: data.value,
            validator: data.validator,
            hint: data.hint,
            onChanged: data.onChanged,
          ),
          const Gap(4),
          BullText(
            data.description,
            style: context.bullType.caption.copyWith(
              color: data.descriptionIsError
                  ? context.appColors.error
                  : context.appColors.textMuted,
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          height: 3,
          trigger: loading,
          backgroundColor: context.appColors.surface,
          foregroundColor: context.appColors.primary,
        ),
      ),
    ),
    body: SafeArea(
      child: BullKeyboardActions(
        doneText: doneLabel,
        disableScroll: true,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: loading
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: .start,
                    children: [
                      const Gap(16),
                      Column(
                        crossAxisAlignment: .start,
                        children: [
                          Row(
                            mainAxisAlignment: .spaceBetween,
                            children: [
                              ExcludeSemantics(
                                child: BullText(
                                  enabledLabel,
                                  style: context.bullType.body.copyWith(
                                    fontWeight: FontWeight.w500,
                                    color: context.appColors.text,
                                  ),
                                ),
                              ),
                              BullSwitch(
                                value: enabled,
                                semanticLabel: enabledLabel,
                                onChanged: onEnabledChanged,
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (error case final message?) ...[
                        const Gap(16),
                        BullInfoCard(
                          description: message,
                          tagColor: context.appColors.error,
                          bgColor: context.appColors.errorContainer,
                        ),
                      ],
                      if (enabled) ...[
                        const Gap(16),
                        _buildField(context, targetBalance),
                        const Gap(16),
                        _buildField(context, triggerBalance),
                        const Gap(16),
                        _buildField(context, maximumFee),
                        const Gap(16),
                        _buildWallet(context, wallet),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    ),
  );
}
