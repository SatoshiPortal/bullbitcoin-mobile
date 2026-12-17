import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Image, ImageProvider, ScrollViewKeyboardDismissBehavior;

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

typedef AutoSwapWalletOption = ({
  String value,
  String label,
  ImageProvider logo,
});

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
  final bool ready;
  final VoidCallback onBack;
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
    required this.ready,
    required this.onBack,
    this.error,
    required this.targetBalance,
    required this.triggerBalance,
    required this.maximumFee,
    required this.wallet,
  });

  Widget _buildField(BuildContext context, AutoSwapFieldData data) {
    final toggleUnit = data.onToggleUnit;
    final unitBadge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                decorateRightAction: false,
                rightActionLabel: toggleUnit == null
                    ? null
                    : data.unit == 'BTC'
                    ? BullUiLocalizations.of(context).amountSwitchToSats
                    : BullUiLocalizations.of(context).amountSwitchToBtc,
                onChanged: data.onChanged,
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
          MergeSemantics(
            child: Semantics(
              label: data.label,
              child: BullDropdown<String>(
                items: [
                  for (final item in data.items)
                    BullPickerItem(
                      value: item.value,
                      label: item.label,
                      leading: Image(image: item.logo, width: 20, height: 20),
                    ),
                ],
                value: data.value,
                validator: data.validator,
                hint: data.hint,
                onChanged: data.items.isEmpty ? null : data.onChanged,
              ),
            ),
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
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    progress: BullFadingLinearProgress(
      height: 3,
      trigger: loading,
      backgroundColor: context.bull.surface,
      foregroundColor: context.bull.primary,
    ),
    scrollable: false,
    body: BullKeyboardActions(
      doneText: doneLabel,
      disableScroll: true,
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            if (error case final message?)
              BullInfoCard(
                description: message,
                tagColor: context.bull.error,
                bgColor: context.bull.errorContainer,
              ),
            if (ready && !loading) ...[
              const Gap(BullSpacing.md),
              _buildField(context, targetBalance),
              const Gap(BullSpacing.md),
              _buildField(context, triggerBalance),
              const Gap(BullSpacing.md),
              _buildField(context, maximumFee),
              const Gap(BullSpacing.md),
              _buildWallet(context, wallet),
            ],
            const Gap(BullSpacing.lg),
          ],
        ),
      ),
    ),
  );
}
