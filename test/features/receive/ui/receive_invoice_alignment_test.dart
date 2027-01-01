import 'package:receive_pages/receive_pages.dart'
    show ReceiveFeesSection, ReceiveLocalizations;
import 'package:bb_mobile/localizations.dart';
import 'package:bb_mobile/localization/app_localizations_context.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:address_view/address_view.dart' show WalletAddress;
import 'package:receive/testing.dart';
import 'package:receive/receive.dart' show ReceiveWallet;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, LiquidNetwork, Network, ScriptType;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:swaps/swaps.dart';

class _Receive extends Mock implements ReceiveBloc {}

const _invoice =
    'lnbc2500u1pvjluezpp5qqqsyqcyq5rqwzqfqqqsyqcyq5rqwzqfqqqsyqcyq5rqwzqfqypq'
    'dq5xysxxatsyp3k7enxv4jsxqzpuaztrnwngzn3kdzw5hydlzf03qdgm2hdq27cqv3agm2aw'
    'hz5se903vruatfhq77w3ls4evs3ch9zw97j25emudupq63nyw24cg27h2rspfj9srp';

Future<void> _mount(
  WidgetTester tester, {
  Network? destination,
  ReceiveType type = ReceiveType.lightning,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final swap = Swap.lnReceive(
    id: 'public-swap-1234',
    keyIndex: 0,
    type: destination is BitcoinNetwork
        ? SwapType.lightningToBitcoin
        : SwapType.lightningToLiquid,
    status: SwapStatus.pending,
    network: destination is BitcoinNetwork
        ? BitcoinNetwork.mainnet
        : LiquidNetwork.mainnet,
    creationTime: DateTime.utc(2026),
    receiveWalletId: 'destination',
    invoice: _invoice,
    fees: const SwapFees(
      boltzPercent: 0.5,
      claimFee: 40,
      serverNetworkFees: 10,
    ),
  ) as LnReceiveSwap;
  final bloc = _Receive();
  when(() => bloc.state).thenReturn(
    ReceiveState(
      type: type,
      wallet: destination == null
          ? null
          : ReceiveWallet(
              id: 'destination',
              network: destination,
              scriptType: ScriptType.bip84,
              signsLocally: true,
              signerDevice: null,
              balanceSat: BigInt.zero,
            ),
      lightningSwap: swap,
      liquidAddress: WalletAddress(
        walletId: 'destination',
        index: 0,
        address: 'lq1qqtestaddress',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
      confirmedNote: 'Coffee',
    ),
  );
  when(() => bloc.fetchDistinctLabels()).thenAnswer((_) async => {});
  when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      localizationsDelegates: const [
        ReceiveLocalizations.delegate,
        bullUiLocalizationsDelegate,
        ...appLocalizationsDelegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => BullAmountScope(
        snapshot: const BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: false,
          isReady: true,
        ),
        writeUnit: (_) async => true,
        child: child!,
      ),
      home: BlocProvider<ReceiveBloc>.value(
        value: bloc,
        child: const Scaffold(body: ReceiveQrContainer()),
      ),
    ),
  );
  if (type == ReceiveType.lightning) {
    await tester.pumpAndSettle();
  } else {
    // The QR placeholder keeps shimmering in this state and never settles.
    await tester.pump();
  }
}

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Golos Text',
    )..addFont(rootBundle.load('assets/fonts/GolosText.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  for (final destination in <Network>[
    LiquidNetwork.mainnet,
    BitcoinNetwork.mainnet,
  ]) {
    testWidgets('Lightning invoice Liquid disclosure for $destination', (
      tester,
    ) async {
      await _mount(tester, destination: destination);
      final context = tester.element(find.byType(ReceiveQrContainer));
      final loc = context.loc;
      final link = find.byType(BullDisclosureLink);
      if (destination is BitcoinNetwork) {
        expect(link, findsNothing);
        return;
      }
      expect(link, findsOneWidget);
      final disclosure = tester.widget<BullDisclosureLink>(link);
      expect(
        disclosure.label,
        'Payments will be converted to Liquid L-BTC (not BTC). Learn more.',
      );
      expect(disclosure.semanticLabel, loc.liquidRiskDisclosureSemanticLabel);
      await tester.tap(link);
      await tester.pumpAndSettle();
      final sheet = tester.widget<BullDisclosureSheet>(
        find.byType(BullDisclosureSheet),
      );
      expect(sheet.title, loc.liquidRiskDisclosureTitle);
      expect(sheet.body, loc.liquidRiskDisclosureBody);
    });
  }

  testWidgets('a Liquid address needs no Liquid disclosure', (tester) async {
    await _mount(
      tester,
      destination: LiquidNetwork.mainnet,
      type: ReceiveType.liquid,
    );
    expect(find.textContaining('lq1qq'), findsOneWidget);
    expect(find.byType(BullDisclosureLink), findsNothing);
  });

  testWidgets('invoice values line up before the fee chevron', (tester) async {
    await _mount(tester);
    // The requested amount, the fees and what arrives.
    final values = find.byType(BullAmount);
    expect(values, findsNWidgets(3));
    const pageGutter = 390.0 - 20;
    const trailingSlot = 16.0 + 4.0;
    final edge = tester.getTopRight(values.at(1)).dx;
    expect(edge, pageGutter - trailingSlot);
    expect(tester.getTopRight(values.at(2)).dx, edge);
    expect(tester.getTopRight(find.text('Coffee')).dx, edge);
  });

  testWidgets('fee details is a named row that opens the sheet', (
    tester,
  ) async {
    await _mount(tester);
    final action = find.bySemanticsLabel('Fee details');
    expect(action, findsOneWidget);
    expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.byType(ReceiveFeesSection), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(ReceiveFeesSection), findsNothing);
  });

  testWidgets('fees sheet ends its values at the gutter and closes', (
    tester,
  ) async {
    await _mount(tester);
    await tester.tap(find.text('Fees'));
    await tester.pumpAndSettle();
    expect(find.text('Server network fees'), findsOneWidget);
    final identifier = tester.widget<BullCopyValue>(find.byType(BullCopyValue));
    expect(identifier.value, 'public-swap-1234');
    expect(
      tester
          .widget<BullTextLink>(
            find.descendant(
              of: find.byType(BullCopyValue),
              matching: find.byType(BullTextLink),
            ),
          )
          .oneLine,
      isTrue,
    );
    final sheetValues = find.descendant(
      of: find.byType(ReceiveFeesSection),
      matching: find.byType(BullAmount),
    );
    expect(sheetValues, findsWidgets);
    for (final element in sheetValues.evaluate()) {
      expect(tester.getTopRight(find.byWidget(element.widget)).dx, 370);
    }

    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(ReceiveFeesSection), findsNothing);
  });
}
