import 'package:address_view_pages/address_view_pages.dart'
    show AddressViewLocalizations;
import 'package:bip85_pages/bip85_pages.dart' show Bip85Localizations;
import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show BitcoinPriceLocalizations;
import 'package:btc_map_pages/btc_map_pages.dart' show BtcMapLocalizations;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeLocalizations;
import 'package:fees_pages/fees_pages.dart' show FeesLocalizations;
import 'package:label_editor_pages/label_editor_pages.dart'
    show LabelEditorLocalizations;
import 'package:overview_pages/overview_pages.dart'
    show OverviewLocalizations, WalletDetailBalanceCard;
import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:scanning_pages/scanning_pages.dart' show ScanningLocalizations;
import 'package:send_pages/send_pages.dart' show SendLocalizations;
import 'package:silent_pages/silent_pages.dart'
    show
        SilentLocalizations,
        SpWalletDetailPage,
        SpWalletHeroScanStatus,
        SpWalletScanStatusDisplay;
import 'package:swap_pages/swap_pages.dart' show SwapLocalizations;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionsLocalizations;
import 'package:views_pages/views_pages.dart' show ViewsLocalizations;
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportLocalizations;
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullUiLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'refresh_frame_checks.dart';

void main() {
  testWidgets('Silent wallet balance moves at quarter speed', (tester) async {
    await mountRefreshFrame(tester, 'tools-sp-wallet-detail');
    await expectFrameRefresh(
      tester,
      first: find.text('Coins'),
      slow: find.byType(WalletDetailBalanceCard),
      refreshLine: false,
    );
  });

  testWidgets('Silent loading keeps its own line through a pull', (
    tester,
  ) async {
    const balance = ValueKey('balance');
    await tester.pumpWidget(
      MaterialApp(
        theme: refreshFrameTheme(),
        localizationsDelegates: const [
          AddressViewLocalizations.delegate,
          Bip85Localizations.delegate,
          BitcoinPriceLocalizations.delegate,
          BtcMapLocalizations.delegate,
          ExchangeLocalizations.delegate,
          FeesLocalizations.delegate,
          LabelEditorLocalizations.delegate,
          OverviewLocalizations.delegate,
          ReceiveLocalizations.delegate,
          ScanningLocalizations.delegate,
          SendLocalizations.delegate,
          SilentLocalizations.delegate,
          SwapLocalizations.delegate,
          TransactionsLocalizations.delegate,
          ViewsLocalizations.delegate,
          ImportLocalizations.delegate,
          BullUiLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: SpWalletDetailPage(
          balance: const SizedBox(key: balance, height: 185),
          isLoading: true,
          status: const SpWalletHeroScanStatus(
            SpWalletScanStatusDisplay.behind,
          ),
          historyByDay: const {},
          onRefresh: simulateAtlasRefresh,
          onBack: () {},
          onSettings: () {},
          onCoins: () {},
          onScan: () {},
          onHeaderValidation: () {},
          onReceive: () {},
          onSend: () {},
        ),
      ),
    );
    // The loading indicator stays in place through a pull without adding
    // a refresh line of its own.
    expect(find.byType(BullFadingLinearProgress), findsOneWidget);
    await expectFrameRefresh(
      tester,
      first: find.text('Coins'),
      slow: find.byKey(balance),
      pageProgress: find.descendant(
        of: find.byType(BullFadingLinearProgress),
        matching: find.byType(LinearProgressIndicator),
      ),
      refreshLine: false,
      settle: false,
    );
    expect(find.byType(BullFadingLinearProgress), findsOneWidget);
  });
}
