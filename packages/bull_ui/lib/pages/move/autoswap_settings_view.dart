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

class AutoSwapSettingsView extends StatelessWidget {
  final String title;
  final String doneLabel;
  final VoidCallback? onBack;
  final bool loading;
  final bool enabled;
  final String enabledLabel;
  final ValueChanged<bool> onEnabledChanged;
  final String? error;
  final Widget targetBalance;
  final Widget triggerBalance;
  final Widget maximumFee;
  final Widget wallet;

  const AutoSwapSettingsView({
    super.key,
    required this.title,
    required this.doneLabel,
    this.onBack,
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
                        const Gap(16),
                        targetBalance,
                        const Gap(16),
                        triggerBalance,
                        const Gap(16),
                        maximumFee,
                        const Gap(16),
                        wallet,
                      ],
                    ],
                  ),
          ),
        ),
      ),
    ),
  );
}
