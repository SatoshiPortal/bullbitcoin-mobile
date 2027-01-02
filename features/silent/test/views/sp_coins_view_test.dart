import 'package:primitives/primitives.dart';
import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/views/sp_coins_view.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../sp_cubit_harness.dart';
import '../sp_test_streams.dart';

import 'package:silent/localizations.dart';
import 'package:silent/src/domain/entities/sp_wallet_data.dart';

Widget _buildPage(SpCubit cubit) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    BullUiLocalizations.delegate,
    ...SilentLocalizations.localizationsDelegates,
  ],
  supportedLocales: SilentLocalizations.supportedLocales,
  home: BlocProvider<SpCubit>.value(value: cubit, child: const SpCoinsView()),
);

void main() {
  late SpCubitHarness harness;
  late MockLoadSpWalletDataUsecase loadUsecase;
  late SpCubit cubit;

  setUp(() {
    harness = SpCubitHarness();
    loadUsecase = harness.loadUsecase;
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => openSpNotificationStream());

    cubit = harness.build();
  });

  tearDown(() => cubit.close());

  Future<void> loadWith(WidgetTester tester, List<SpCoin> coins) async {
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(spWalletData(coins: coins)),
    );
    await cubit.load();
    await tester.pumpWidget(_buildPage(cubit));
    await tester.pump();
  }

  testWidgets('renders coins with amount, source badge, and confirmation', (
    tester,
  ) async {
    await loadWith(tester, [
      SpCoin(
        source: SpCoinSource.taproot,
        outpoint: (txId: 'aabbccddeeff00112233', vout: 0),
        amountSat: Sats.fromInt(50000),
        height: 850000,
        status: SpCoinStatus.unspent,
      ),
      SpCoin(
        source: SpCoinSource.sp,
        outpoint: (txId: 'ffeeddccbbaa99887766', vout: 1),
        amountSat: Sats.fromInt(1000),
        height: null,
        status: SpCoinStatus.unconfirmed,
      ),
      SpCoin(
        source: SpCoinSource.sp,
        outpoint: (txId: 'cafebabedeadbeef0011', vout: 2),
        amountSat: Sats.fromInt(7000),
        height: 840000,
        status: SpCoinStatus.spent,
      ),
      SpCoin(
        source: SpCoinSource.sp,
        outpoint: (txId: '00112233445566778899', vout: 3),
        amountSat: Sats.fromInt(2000),
        height: 860000,
        status: SpCoinStatus.confirmedUnverified,
      ),
      SpCoin(
        source: SpCoinSource.sp,
        outpoint: (txId: '99887766554433221100', vout: 4),
        amountSat: Sats.fromInt(3000),
        height: null,
        status: SpCoinStatus.verifyFailed,
      ),
    ]);

    expect(find.text('50,000 SATS', findRichText: true), findsOneWidget);
    expect(find.text('1,000 SATS', findRichText: true), findsOneWidget);
    expect(find.text('TR'), findsOneWidget);
    expect(find.text('SP'), findsNWidgets(4));
    expect(find.textContaining('Block 850000'), findsOneWidget);
    // Status icons with tooltips, one per status.
    expect(find.byTooltip('Unspent'), findsOneWidget);
    expect(find.byTooltip('Unconfirmed'), findsOneWidget);
    expect(find.byTooltip('Spent'), findsOneWidget);
    // A coin that is not proven yet, or whose proof failed, reads as neither
    // confirmed nor spent.
    expect(find.byTooltip('Verifying'), findsOneWidget);
    expect(find.byTooltip('Verification failed'), findsOneWidget);
  });

  testWidgets('shows empty state when there are no coins', (tester) async {
    await loadWith(tester, const []);

    expect(find.text('No coins yet'), findsOneWidget);
  });
}
