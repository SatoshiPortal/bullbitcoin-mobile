import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;

import '../generated/l10n/swap_localizations.dart';
import 'swap_date_format.dart';
import 'swap_restore_page.dart' show SwapRestoreKind;

enum SwapRescueWarningKind { shortLockup, unverifiedLockup }

typedef SwapRescueWalletOption = ({String value, String name});

typedef SwapRescueDetails = ({
  DateTime createdAt,
  String id,
  SwapRestoreKind kind,
  bool isRescuable,
  int? providerLockupSats,
  int? ownLockupSats,
  String route,
});

class SwapRescuePage extends StatelessWidget {
  final VoidCallback onBack;
  final SwapRescueDetails details;
  final SwapRescueWarningKind? warning;
  final List<SwapRescueWalletOption> wallets;
  final String? wallet;
  final ValueChanged<String> onWalletChanged;
  final VoidCallback? onRetry;
  final VoidCallback? onRescue;
  final Widget? hero;

  const SwapRescuePage({
    super.key,
    required this.onBack,
    required this.details,
    this.warning,
    required this.wallets,
    this.wallet,
    required this.onWalletChanged,
    this.onRetry,
    this.onRescue,
    this.hero,
  });

  @override
  Widget build(BuildContext context) {
    final copy = SwapLocalizations.of(context);
    final isCrossChain = details.kind == SwapRestoreKind.crossChain;
    final kindLabel = switch (details.kind) {
      SwapRestoreKind.lightningSend => copy.swapRestoreKindLightningSend,
      SwapRestoreKind.lightningReceive => copy.swapRestoreKindLightningReceive,
      SwapRestoreKind.crossChain => copy.swapRestoreKindCrossChain,
    };
    final rescueLabel = warning != null
        ? copy.swapRescueAnywayButton
        : copy.swapRescueButton;
    final rescue = BullStackAction(label: rescueLabel, onPressed: onRescue);
    final retry = onRetry;
    return BullPageShell(
      title: copy.swapRescueTitle,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (hero case final amount?) ...[amount, const Gap(BullSpacing.lg)],
          BullDetailsTable(
            framed: false,
            items: [
              _row(
                copy.swapRescueCreatedLabel,
                swapLocalDate(details.createdAt, includeTime: true),
                singleLine: true,
              ),
              BullDetailsTableItem(
                label: isCrossChain
                    ? copy.swapRescueTransferId
                    : copy.swapRescueIdLabel,
                mutedLabel: true,
                singleLineLabel: true,
                displayWidget: BullCopyValue(
                  value: details.id,
                  copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
                  semanticsLabel: isCrossChain
                      ? copy.swapRescueTransferId
                      : copy.swapRescueIdLabel,
                  textAlign: TextAlign.end,
                  copiedMessage: copy.copiedToClipboard,
                ),
              ),
              _row(copy.swapRescueTypeLabel, kindLabel),
              _row(
                isCrossChain
                    ? copy.swapRescueTransferStatus
                    : copy.swapRescueStatusLabel,
                details.isRescuable
                    ? copy.coreSwapsStatusPending
                    : copy.coreSwapsStatusCompleted,
              ),
              if (details.providerLockupSats case final sats?)
                _amountRow(context, copy.swapRescueProviderLockupLabel, sats),
              if (details.ownLockupSats case final sats?)
                _amountRow(context, copy.swapRescueOwnLockupLabel, sats),
              _row(copy.swapRescueRouteLabel, details.route),
            ],
          ),
          if (warning case final warningKind?) ...[
            const Gap(BullSpacing.md),
            BullNotice(
              title: switch (warningKind) {
                SwapRescueWarningKind.shortLockup =>
                  copy.swapRescueShortLockupWarning,
                SwapRescueWarningKind.unverifiedLockup =>
                  copy.swapRescueUnverifiedLockupWarning,
              },
              body: switch (warningKind) {
                SwapRescueWarningKind.shortLockup =>
                  copy.swapRescueShortLockupWarningDescription,
                SwapRescueWarningKind.unverifiedLockup =>
                  copy.swapRescueUnverifiedLockupWarningDescription,
              },
              tone: BullNoticeTone.warning,
              tinted: true,
            ),
          ],
          const Gap(BullSpacing.lg),
          BullDropdown<String>(
            label: copy.swapRescueWalletLabel,
            value: wallet,
            hint: copy.swapRescueWalletHint,
            items: [
              for (final wallet in wallets)
                BullPickerItem(value: wallet.value, label: wallet.name),
            ],
            onChanged: onWalletChanged,
          ),
        ],
      ),
      footer: BullActionStack(
        primary: retry == null
            ? rescue
            : BullStackAction(
                label: copy.swapRescueRetryLockup,
                onPressed: retry,
              ),
        secondary: [if (retry != null) rescue],
      ),
    );
  }

  Widget _amountRow(BuildContext context, String label, int sats) {
    final preferences = BullAmountScope.maybeOf(context)?.snapshot;
    if (preferences == null ||
        !preferences.isReady ||
        preferences.hideAmounts) {
      return _row(label, BullUiLocalizations.of(context).amountHidden);
    }
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: BullAmountText.sats(
        sats,
        textAlign: TextAlign.end,
        style: context.bullType.body.copyWith(
          fontWeight: FontWeight.w500,
          color: context.bull.onSurface,
        ),
      ),
    );
  }

  BullDetailsTableItem _row(
    String label,
    String value, {
    bool singleLine = false,
  }) => BullDetailsTableItem(
    label: label,
    displayValue: value,
    mutedLabel: true,
    singleLineLabel: singleLine,
  );
}
