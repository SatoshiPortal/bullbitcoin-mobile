import 'package:overview_pages/overview_pages.dart' show OverviewLocalizations;

import 'package:bitcoin_price/testing.dart' show BitcoinPriceFixture;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart' show MultiBlocProvider;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/src/domain/overview_catalogue.dart'
    show OverviewWalletSelection;
import 'package:overview/src/widgets/wallet_picker.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, LiquidNetwork;
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:sync/sync.dart' show WalletKey;

const _copy = (
  defaultBitcoinTitle: 'Secure Bitcoin',
  defaultLiquidTitle: 'Instant payments',
  bitcoinDescription: 'Bitcoin',
  liquidDescription: 'Liquid',
  remoteDescription: 'Watch-Signer',
  watchOnlyDescription: 'Watch-Only',
  unavailableLabel: 'Unavailable',
  silentTitle: 'Silent',
  silentDescription: 'Experimental',
);

WalletPickerRow _row(WalletKey key, int? balanceSat) => (
  selection: (key: key, label: null, isDefault: true),
  signer: WalletSigner.local,
  origin: 'test',
  balanceSat: balanceSat,
  isSyncing: false,
);

void main() {
  final bitcoin = WalletKey(id: 'btc', network: BitcoinNetwork.regtest);
  final liquid = WalletKey(id: 'lbtc', network: LiquidNetwork.regtest);

  Future<List<OverviewWalletSelection>> pump(
    WidgetTester tester, {
    required int? bitcoinBalance,
  }) async {
    final picked = <OverviewWalletSelection>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        localizationsDelegates: const [
          OverviewLocalizations.delegate,
          bullUiLocalizationsDelegate,
        ],
        home: MultiBlocProvider(
          providers: [BitcoinPriceFixture.prices()],
          child: BullAmountScope(
            snapshot: const BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: false,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: Scaffold(
              body: WalletPicker.localSigners(
                rows: [_row(bitcoin, bitcoinBalance), _row(liquid, 88727)],
                copy: _copy,
                onSelected: picked.add,
                needs: (sats: 43761, shortLabel: 'Insufficient balance'),
              ),
            ),
          ),
        ),
      ),
    );
    return picked;
  }

  testWidgets(
    'a wallet that cannot cover it says so in red and cannot be picked',
    (tester) async {
      final picked = await pump(tester, bitcoinBalance: 39602);

      final label = tester.widget<Text>(find.text('Insufficient balance'));
      final context = tester.element(find.text('Insufficient balance'));
      expect(label.style?.color, context.bull.error);
      expect(find.byType(Opacity), findsNothing);
      await tester.tap(find.text('Secure Bitcoin'));
      await tester.tap(find.text('Instant payments'));
      expect(picked.map((s) => s.key), [liquid]);
    },
  );

  testWidgets('a balance exactly the payment leaves nothing for the fee', (
    tester,
  ) async {
    final picked = await pump(tester, bitcoinBalance: 43761);

    await tester.tap(find.text('Secure Bitcoin'));
    expect(picked, isEmpty);
  });

  testWidgets('a balance not known yet stays pickable', (tester) async {
    final picked = await pump(tester, bitcoinBalance: null);

    expect(find.text('Insufficient balance'), findsNothing);
    await tester.tap(find.text('Secure Bitcoin'));
    expect(picked.map((s) => s.key), [bitcoin]);
  });
}
