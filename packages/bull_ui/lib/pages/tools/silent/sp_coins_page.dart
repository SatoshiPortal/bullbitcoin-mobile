import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount, StringFormatting;

enum SpCoinSourceDisplay { sp, segwit, taproot, other }

enum SpCoinStatusDisplay { unconfirmed, unspent, spent }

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
    final loc = BullUiLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: Text(
          loc.coinsTitle,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w500,
          ),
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
            : ListView.builder(
                itemCount: coins.length,
                itemBuilder: (context, index) =>
                    _row(context, loc, coins[index]),
              ),
      ),
    );
  }

  Widget _row(BuildContext context, BullUiLocalizations loc, SpCoinItem coin) {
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
        Icons.schedule,
        colors.textMuted,
        loc.silentUnconfirmed,
      ),
      SpCoinStatusDisplay.unspent => (
        Icons.check_circle,
        colors.success,
        loc.silentCoinStatusUnspent,
      ),
      SpCoinStatusDisplay.spent => (
        Icons.remove_circle,
        colors.textMuted,
        loc.silentCoinStatusSpent,
      ),
    };
    final subtitle = loc.silentCoinSubtitle(
      StringFormatting.truncateMiddle(
        '${coin.txId}:${coin.vout}',
        head: 10,
        tail: 8,
        placeholder: '…',
      ),
      coin.blockHeight != null
          ? loc.silentBlockLabel('${coin.blockHeight}')
          : loc.silentUnconfirmed,
    );
    return ListTile(
      leading: SpBadge(label: badgeLabel, color: badgeColor),
      title: Text(FormatAmount.sats(coin.amountSat)),
      subtitle: Text(
        subtitle,
        style: context.bullType.label
            .copyWith(fontWeight: FontWeight.w400)
            .copyWith(color: colors.textMuted),
      ),
      trailing: Tooltip(
        message: statusLabel,
        child: Icon(icon, color: iconColor),
      ),
    );
  }
}
