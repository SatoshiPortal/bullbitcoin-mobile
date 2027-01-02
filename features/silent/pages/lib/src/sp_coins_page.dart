import '../generated/l10n/silent_localizations.dart' show SilentLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show StringFormatting;

enum SpCoinSourceDisplay { sp, segwit, taproot, other }

enum SpCoinStatusDisplay {
  unconfirmed,
  verifying,
  unspent,
  verificationFailed,
  spent,
}

typedef SpCoinItem = ({
  int amountSat,
  String txId,
  int vout,
  int? blockHeight,
  SpCoinSourceDisplay source,
  SpCoinStatusDisplay status,
});

class SpBadge extends StatelessWidget {
  final String label;
  final Color color;

  const SpBadge({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) => BullBadge(
    label: label,
    background: color.withValues(alpha: 0.15),
    foreground: color,
    border: Border.all(color: color),
  );
}

class SpCoinsPage extends StatelessWidget {
  final List<SpCoinItem> coins;
  final VoidCallback? onBack;

  const SpCoinsPage({super.key, required this.coins, this.onBack});

  @override
  Widget build(BuildContext context) {
    final loc = SilentLocalizations.of(context);
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: loc.coinsTitle,
          onBack: onBack ?? () => Navigator.maybePop(context),
        ),
      ),
      body: SafeArea(
        child: coins.isEmpty
            ? Center(
                child: Text(
                  loc.silentCoinsEmpty,
                  style: context.bullType.body.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.page,
                  vertical: BullSpacing.sm,
                ),
                itemCount: coins.length,
                separatorBuilder: (context, _) => Divider(
                  height: BullSizes.borderHairline,
                  thickness: BullSizes.borderHairline,
                  color: context.bull.outlineVariant,
                ),
                itemBuilder: (context, index) =>
                    _row(context, loc, coins[index]),
              ),
      ),
    );
  }

  Widget _row(BuildContext context, SilentLocalizations loc, SpCoinItem coin) {
    final colors = context.bull;
    final (badgeLabel, badgeColor) = switch (coin.source) {
      SpCoinSourceDisplay.sp => (loc.silentCoinSourceSp, colors.success),
      SpCoinSourceDisplay.segwit => (
        loc.silentCoinSourceSegwit,
        colors.primary,
      ),
      SpCoinSourceDisplay.taproot => (
        loc.silentCoinSourceTaproot,
        colors.tertiary,
      ),
      SpCoinSourceDisplay.other => (
        loc.silentCoinSourceOther,
        colors.textMuted,
      ),
    };
    final (icon, iconColor, statusLabel) = switch (coin.status) {
      SpCoinStatusDisplay.unconfirmed => (
        BullIcons.schedule,
        colors.textMuted,
        loc.silentUnconfirmed,
      ),
      SpCoinStatusDisplay.verifying => (
        BullIcons.schedule,
        colors.textMuted,
        loc.silentVerifying,
      ),
      SpCoinStatusDisplay.unspent => (
        BullIcons.checkCircle,
        colors.success,
        loc.silentCoinStatusUnspent,
      ),
      SpCoinStatusDisplay.verificationFailed => (
        BullIcons.errorOutline,
        colors.error,
        loc.silentVerificationFailed,
      ),
      SpCoinStatusDisplay.spent => (
        BullIcons.removeCircleOutline,
        colors.textMuted,
        loc.silentCoinStatusSpent,
      ),
    };
    final outpoint = '${coin.txId}:${coin.vout}';
    final truncatedOutpoint = StringFormatting.truncateMiddle(
      outpoint,
      head: 10,
      tail: 8,
      placeholder: '…',
    );
    final amount = BullAmountText.sats(coin.amountSat);
    final subtitle = loc.silentCoinSubtitle(
      truncatedOutpoint,
      coin.blockHeight != null
          ? loc.silentBlockLabel('${coin.blockHeight}')
          : loc.silentUnconfirmed,
    );
    return BullListRow(
      leading: SpBadge(label: badgeLabel, color: badgeColor),
      title: subtitle,
      // The tap label already reads the amount along with the outpoint.
      valueWidget: ExcludeSemantics(child: amount),
      showChevron: false,
      tapLabel: loc.silentCoinInspectLabel(outpoint, amount.label),
      longPressAction: (
        label: loc.copyDialogButton,
        onPressed: () =>
            copyWithFeedback(context, outpoint, loc.copiedToClipboard),
      ),
      onTap: () => BullValueSheet.show(
        context,
        title: loc.coinsTitle,
        value: outpoint,
        copyLabel: loc.copyDialogButton,
        copiedMessage: loc.copiedToClipboard,
      ),
      trailing: Tooltip(
        message: statusLabel,
        child: BullIcon(icon, size: 20, color: iconColor),
      ),
    );
  }
}
