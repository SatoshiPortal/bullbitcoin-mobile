import 'package:bull_ui/bull_ui.dart';

typedef SwapRescueDetails = ({
  ({String label, String value}) created,
  ({String label, String value, String copiedMessage}) identifier,
  ({String label, String value}) type,
  ({String label, String value}) status,
  ({String label, String value})? providerLockup,
  ({String label, String value})? ownLockup,
  ({String label, String value}) route,
});

class SwapRescuePage extends StatelessWidget {
  final String title;
  final VoidCallback onBack;
  final SwapRescueDetails details;
  final ({String title, String description})? warning;
  final String walletLabel;
  final String walletHint;
  final List<({String value, String label})> wallets;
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
          BullDetailsTable(
            framed: false,
            items: [
              _row(details.created, singleLine: true),
              BullDetailsTableItem(
                label: details.identifier.label,
                mutedLabel: true,
                singleLineLabel: true,
                displayWidget: BullCopyValue(
                  value: details.identifier.value,
                  text: bullShortIdentifier(details.identifier.value),
                  textAlign: TextAlign.end,
                  copiedMessage: details.identifier.copiedMessage,
                ),
              ),
              _row(details.type),
              _row(details.status),
              if (details.providerLockup case final row?) _row(row),
              if (details.ownLockup case final row?) _row(row),
              _row(details.route),
            ],
          ),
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
            items: [
              for (final wallet in wallets)
                BullPickerItem(value: wallet.value, label: wallet.label),
            ],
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

  BullDetailsTableItem _row(
    ({String label, String value}) row, {
    bool singleLine = false,
  }) => BullDetailsTableItem(
    label: row.label,
    displayValue: row.value,
    mutedLabel: true,
    singleLineLabel: singleLine,
  );
}
