import 'package:bull_ui/bull_ui.dart';

class SwapRescuePage extends StatelessWidget {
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
  final Widget? hero;

  const SwapRescuePage({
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
    this.hero,
  });

  @override
  Widget build(BuildContext context) {
    final retry = this.retry;
    final rescue = BullStackAction(label: rescueLabel, onPressed: onRescue);
    return BullPageShell(
      title: title,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (hero case final amount?) ...[amount, const Gap(BullSpacing.lg)],
          BullDetailsTable(items: details, framed: false),
          if (warning case final warning?) ...[
            const Gap(BullSpacing.md),
            BullNotice(
              title: warning.title,
              body: warning.description,
              tone: BullNoticeTone.warning,
              tinted: true,
            ),
          ],
          const Gap(BullSpacing.lg),
          Text(walletLabel, style: context.bullType.body),
          const Gap(BullSpacing.xs),
          BullDropdown<String>(
            value: wallet,
            hint: walletHint,
            items: wallets,
            onChanged: onWalletChanged,
          ),
        ],
      ),
      footer: BullActionStack(
        primary: retry == null
            ? rescue
            : BullStackAction(label: retry.label, onPressed: retry.onPressed),
        secondary: [if (retry != null) rescue],
      ),
    );
  }
}
