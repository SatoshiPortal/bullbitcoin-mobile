import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount, StringFormatting;
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_coin_source_l10n.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/ui/widgets/sp_badge.dart';

class SpCoinsScreen extends StatelessWidget {
  const SpCoinsScreen({super.key});

  @override
  Widget build(BuildContext context) => SpCoinsPage(
    title: context.silentLoc.coinsTitle,
    emptyLabel: context.silentLoc.silentCoinsEmpty,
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
        Icons.schedule,
        context.bull.textMuted,
        context.silentLoc.silentUnconfirmed,
      ),
      SpCoinStatus.unspent => (
        Icons.check_circle,
        context.bull.success,
        context.silentLoc.silentCoinStatusUnspent,
      ),
      SpCoinStatus.spent => (
        Icons.remove_circle,
        context.bull.textMuted,
        context.silentLoc.silentCoinStatusSpent,
      ),
    };
    return (
      amount: FormatAmount.sats(coin.amountSat.value.toInt()),
      subtitle: context.silentLoc.silentCoinSubtitle(
        StringFormatting.truncateMiddle(
          '${coin.outpoint.txId}:${coin.outpoint.vout}',
          head: 10,
          tail: 8,
          placeholder: '…',
        ),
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
    );
  }
}
