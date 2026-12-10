import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';

class SwapRescueView extends StatelessWidget {
  final String title;
  final VoidCallback onBack;
  final List<BullDetailsTableItem> details;
  final ({String title, String description})? warning;
  final String walletLabel;
  final String walletHint;
  final List<BullPickerItem<String>> wallets;
  final String? wallet;
  final ValueChanged<String> onWalletChanged;
  final ({String label, VoidCallback onPressed})? retry;
  final String rescueLabel;
  final VoidCallback? onRescue;

  const SwapRescueView({
    super.key,
    required this.title,
    required this.onBack,
    required this.details,
    this.warning,
    required this.walletLabel,
    required this.walletHint,
    required this.wallets,
    this.wallet,
    required this.onWalletChanged,
    this.retry,
    required this.rescueLabel,
    this.onRescue,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          BullTopBar(title: title, onBack: onBack),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                BullDetailsTable(items: details),
                if (warning case final warning?) ...[
                  const Gap(16),
                  BullInfoCard(
                    title: warning.title,
                    description: warning.description,
                    tagColor: context.appColors.error,
                    bgColor: context.appColors.errorContainer,
                  ),
                ],
                const Gap(24),
                Column(
                  crossAxisAlignment: .start,
                  children: [
                    BullText(
                      walletLabel,
                      style: context.bullType.body,
                      color: context.bull.text,
                    ),
                    const Gap(8),
                    BullDropdown<String>(
                      value: wallet,
                      hint: walletHint,
                      items: wallets,
                      onChanged: onWalletChanged,
                    ),
                  ],
                ),
                const Gap(24),
                if (retry case final retry?) ...[
                  BullButton.secondary(
                    label: retry.label,
                    onPressed: retry.onPressed,
                  ),
                  const Gap(12),
                ],
                BullButton.primary(label: rescueLabel, onPressed: onRescue),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
