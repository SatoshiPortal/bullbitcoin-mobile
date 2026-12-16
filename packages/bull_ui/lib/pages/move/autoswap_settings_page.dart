import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppBar,
        BackButton,
        PreferredSize,
        Scaffold,
        ScrollViewKeyboardDismissBehavior,
        Size;

typedef AutoSwapFieldData = ({
  String label,
  String value,
  String unit,
  String description,
  ValueChanged<String> onChanged,
});

typedef AutoSwapWalletFieldData = ({
  String label,
  String value,
  List<BullPickerItem<String>> items,
  String description,
  ValueChanged<String> onChanged,
});

class AutoSwapSettingsPage extends StatelessWidget {
  final String title;
  final String doneLabel;
  final VoidCallback? onBack;
  final bool loading;
  final bool enabled;
  final String enabledLabel;
  final ValueChanged<bool> onEnabledChanged;
  final String? error;
  final Widget? targetBalance;
  final Widget? triggerBalance;
  final Widget? maximumFee;
  final Widget? wallet;
  final AutoSwapFieldData? targetBalanceData;
  final AutoSwapFieldData? triggerBalanceData;
  final AutoSwapFieldData? maximumFeeData;
  final AutoSwapWalletFieldData? walletData;

  const AutoSwapSettingsPage({
    super.key,
    required this.title,
    required this.doneLabel,
    this.onBack,
    required this.loading,
    required this.enabled,
    required this.enabledLabel,
    required this.onEnabledChanged,
    this.error,
    this.targetBalance,
    this.triggerBalance,
    this.maximumFee,
    this.wallet,
    this.targetBalanceData,
    this.triggerBalanceData,
    this.maximumFeeData,
    this.walletData,
  });

  Widget _buildField(AutoSwapFieldData data) => Column(
    crossAxisAlignment: .stretch,
    children: [
      BullText(data.label, role: .body),
      const Gap(8),
      BullInputText(
        value: data.value,
        semanticLabel: data.label,
        suffixText: data.unit,
        onlyNumbers: true,
        onChanged: data.onChanged,
      ),
      const Gap(8),
      BullText(data.description, role: .label),
    ],
  );

  Widget _buildWallet(AutoSwapWalletFieldData data) => Column(
    crossAxisAlignment: .stretch,
    children: [
      BullText(data.label, role: .body),
      const Gap(8),
      BullDropdown<String>(
        value: data.value,
        items: data.items,
        onChanged: data.onChanged,
      ),
      const Gap(8),
      BullText(data.description, role: .label),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      leading: onBack == null ? null : BackButton(onPressed: onBack),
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
                        if (targetBalance ??
                                switch (targetBalanceData) {
                                  final data? => _buildField(data),
                                  null => null,
                                }
                            case final target?) ...[
                          const Gap(16),
                          target,
                        ],
                        if (triggerBalance ??
                                switch (triggerBalanceData) {
                                  final data? => _buildField(data),
                                  null => null,
                                }
                            case final trigger?) ...[
                          const Gap(16),
                          trigger,
                        ],
                        if (maximumFee ??
                                switch (maximumFeeData) {
                                  final data? => _buildField(data),
                                  null => null,
                                }
                            case final fee?) ...[
                          const Gap(16),
                          fee,
                        ],
                        if (wallet ??
                                switch (walletData) {
                                  final data? => _buildWallet(data),
                                  null => null,
                                }
                            case final walletWidget?) ...[
                          const Gap(16),
                          walletWidget,
                        ],
                      ],
                    ],
                  ),
          ),
        ),
      ),
    ),
  );
}
