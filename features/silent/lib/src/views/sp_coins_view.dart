import 'package:silent_pages/silent_pages.dart'
    show SpCoinSourceDisplay, SpCoinStatusDisplay, SpCoinsPage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:silent/src/presentation/sp_cubit.dart';

class SpCoinsView extends StatelessWidget {
  const SpCoinsView({super.key});

  @override
  Widget build(BuildContext context) => SpCoinsPage(
    onBack: () => Navigator.of(context).maybePop(),
    coins: [
      for (final coin in context.watch<SpCubit>().state.coins)
        (
          amountSat: coin.amountSat.value.toInt(),
          txId: coin.outpoint.txId,
          vout: coin.outpoint.vout,
          blockHeight: coin.height,
          source: switch (coin.source) {
            SpCoinSource.sp => SpCoinSourceDisplay.sp,
            SpCoinSource.segwit => SpCoinSourceDisplay.segwit,
            SpCoinSource.taproot => SpCoinSourceDisplay.taproot,
            SpCoinSource.other => SpCoinSourceDisplay.other,
          },
          status: switch (coin.status) {
            SpCoinStatus.unconfirmed => SpCoinStatusDisplay.unconfirmed,
            SpCoinStatus.confirmedUnverified => SpCoinStatusDisplay.verifying,
            SpCoinStatus.unspent => SpCoinStatusDisplay.unspent,
            SpCoinStatus.verifyFailed => SpCoinStatusDisplay.verificationFailed,
            SpCoinStatus.spent => SpCoinStatusDisplay.spent,
          },
        ),
    ],
  );
}
