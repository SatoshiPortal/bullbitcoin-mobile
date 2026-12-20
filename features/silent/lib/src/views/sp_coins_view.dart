import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart' show FormatAmount, StringFormatting;
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_coin_source_l10n.dart';
import 'package:silent/src/presentation/sp_cubit.dart';

class SpCoinsView extends StatelessWidget {
  const SpCoinsView({super.key});

  @override
  Widget build(BuildContext context) => SpCoinsPage(
    title: context.silentLoc.coinsTitle,
    emptyLabel: context.silentLoc.silentCoinsEmpty,
    onBack: () => Navigator.of(context).maybePop(),
    coins: context
        .watch<SpCubit>()
        .state
        .coins
        .map((coin) => _row(context, coin))
        .toList(),
  );

  SpCoinRowData _row(BuildContext context, SpCoin coin) {
    final (icon, color, tooltip) = switch (coin.status) {
      SpCoinStatus.unconfirmed => (
        BullIcons.schedule,
        context.bull.textMuted,
        context.silentLoc.silentUnconfirmed,
      ),
      SpCoinStatus.unspent => (
        BullIcons.checkCircle,
        context.bull.success,
        context.silentLoc.silentCoinStatusUnspent,
      ),
      SpCoinStatus.spent => (
        BullIcons.removeCircleOutline,
        context.bull.textMuted,
        context.silentLoc.silentCoinStatusSpent,
      ),
    };
    final outpoint = '${coin.outpoint.txId}:${coin.outpoint.vout}';
    final truncatedOutpoint = StringFormatting.truncateMiddle(
      outpoint,
      head: 10,
      tail: 8,
      placeholder: '…',
    );
    final amount = FormatAmount.sats(coin.amountSat.value.toInt());
    return (
      amount: amount,
      subtitle: context.silentLoc.silentCoinSubtitle(
        truncatedOutpoint,
        coin.height != null
            ? context.silentLoc.silentBlockLabel('${coin.height}')
            : context.silentLoc.silentUnconfirmed,
      ),
      badge: SpBadge(
        label: coin.source.shortLabel(context),
        color: coin.source.sourceColor(context),
      ),
      statusIcon: icon,
      statusColor: color,
      statusLabel: tooltip,
      onTap: () => BullIdentifierSheet.show(
        context,
        title: context.silentLoc.coinsTitle,
        value: outpoint,
        copyLabel: context.silentLoc.copyDialogButton,
        copiedMessage: context.silentLoc.copiedToClipboard,
      ),
      tapLabel: context.silentLoc.silentCoinInspectLabel(
        truncatedOutpoint,
        amount,
      ),
    );
  }
}
