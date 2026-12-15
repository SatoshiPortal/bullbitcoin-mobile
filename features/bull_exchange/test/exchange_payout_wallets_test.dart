import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow_bloc.dart';
import 'package:bull_exchange/src/buy/views/buy_entry_view.dart';
import 'package:bull_exchange/src/exchange_payout_wallets.dart';
import 'package:bull_exchange/src/limit_orders/limit_order_flow_shell.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_flow.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_flow_bloc.dart';
import 'package:bull_exchange/src/limit_orders/views/limit_order_pages.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart' show LnAddressPaymentRequest;
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart'
    show walletRegistrationForTesting, walletSelectionForTesting;
import 'package:sync/sync.dart';
import 'package:sync/write.dart' show WalletNativeLifecycle;

import 'buy/buy_fixtures.dart';
import 'limit_orders/limit_order_fixtures.dart';

class _WalletInventory extends Mock implements WalletInventory {}

class _NativeLifecycle extends Mock implements WalletNativeLifecycle {}

class _Orders extends Mock implements ExchangeOrders {}

class _LimitOrders extends Mock implements ExchangeLimitOrders {}

class _PayjoinSessions extends Mock implements PayjoinSessions {}

class _PayjoinReceiver extends Mock implements PayjoinReceiver {}

class _PayjoinPolicyAccess extends Mock implements PayjoinPolicyAccess {}

const _validMainnetBtc = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';

Widget _payoutField({
  required BtcNetwork type,
  required String value,
  required String label,
  required String hint,
  required bool enabled,
  required ValueChanged<String> onChanged,
  required ValueChanged<String?> onValidated,
}) => TextField(
  key: ValueKey('payout-field-$type'),
  decoration: InputDecoration(labelText: label, hintText: hint),
  onChanged: onChanged,
);

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(BitcoinNetwork.mainnet);
    registerFallbackValue(
      WalletKey(id: 'fallback', network: BitcoinNetwork.mainnet),
    );
  });

  late _WalletInventory inventory;
  late _NativeLifecycle native;
  late WalletRegistration btcWallet;
  late WalletRegistration liquidWallet;

  setUp(() {
    inventory = _WalletInventory();
    native = _NativeLifecycle();
    btcWallet = walletRegistrationForTesting(
      id: 'w-btc',
      network: BitcoinNetwork.mainnet,
      label: 'Savings',
      isDefault: true,
      signer: WalletSigner.local,
    );
    liquidWallet = walletRegistrationForTesting(
      id: 'w-lq',
      network: LiquidNetwork.mainnet,
      label: 'Liquid Wallet',
      isDefault: true,
      signer: WalletSigner.local,
    );

    when(() => inventory.walletsForNetwork(any())).thenAnswer((
      invocation,
    ) async {
      final network = invocation.positionalArguments.first as Network;
      return switch (network) {
        BitcoinNetwork.mainnet => Ok(walletSelectionForTesting([btcWallet])),
        LiquidNetwork.mainnet => Ok(walletSelectionForTesting([liquidWallet])),
        _ => Ok(walletSelectionForTesting(const [])),
      };
    });
    when(() => inventory.readWallet('w-btc'))
        .thenAnswer((_) async => Ok(btcWallet));
    when(() => inventory.readWallet('w-lq'))
        .thenAnswer((_) async => Ok(liquidWallet));
  });

  group('ExchangePayoutWallets', () {
    test(
      'defaults receivingOff to false and exposes Bitcoin wallets',
      () async {
        when(
          () => native.receive(
            WalletKey(id: 'w-btc', network: BitcoinNetwork.mainnet),
            advance: false,
          ),
        ).thenAnswer(
          (_) async => const Ok((address: _validMainnetBtc, index: 0)),
        );

        final payouts = ExchangePayoutWallets(inventory, native);

        switch (await payouts.walletsForNetwork(BitcoinNetwork.mainnet)) {
          case Ok(:final value):
            expect(value.wallets, [btcWallet]);
          case Err(:final failure):
            fail('Unexpected failure: $failure');
        }
        switch (await payouts.walletsForNetwork(LiquidNetwork.mainnet)) {
          case Ok(:final value):
            expect(value.wallets, [liquidWallet]);
          case Err(:final failure):
            fail('Unexpected failure: $failure');
        }
        expect(
          await payouts.receive(btcWallet, advance: false),
          _validMainnetBtc,
        );
      },
    );

    test('while receivingOff is true, Bitcoin networks list no wallets and receive returns null while Liquid stays unchanged', () async {
      final receivingOff = ValueNotifier<bool>(true);
      addTearDown(receivingOff.dispose);
      final payouts = ExchangePayoutWallets(
        inventory,
        native,
        receivingOff: receivingOff,
      );

      for (final network in const [
        BitcoinNetwork.mainnet,
        BitcoinNetwork.testnet,
        BitcoinNetwork.regtest,
      ]) {
        switch (await payouts.walletsForNetwork(network)) {
          case Ok(:final value):
            expect(value.wallets, isEmpty);
          case Err(:final failure):
            fail('Unexpected failure on $network: $failure');
        }
      }

      switch (await payouts.walletsForNetwork(LiquidNetwork.mainnet)) {
        case Ok(:final value):
          expect(value.wallets, [liquidWallet]);
        case Err(:final failure):
          fail('Unexpected failure on Liquid: $failure');
      }

      expect(await payouts.receive(btcWallet, advance: false), isNull);
      expect(
        await payouts.receive(btcWallet, advance: true, requiresDefault: true),
        isNull,
      );
      verifyNever(() => native.receive(any(), advance: any(named: 'advance')));
    });

    test('responds dynamically as receivingOff toggles', () async {
      when(
        () => native.receive(
          WalletKey(id: 'w-btc', network: BitcoinNetwork.mainnet),
          advance: false,
        ),
      ).thenAnswer(
        (_) async => const Ok((address: _validMainnetBtc, index: 0)),
      );

      final receivingOff = ValueNotifier<bool>(false);
      addTearDown(receivingOff.dispose);
      final payouts = ExchangePayoutWallets(
        inventory,
        native,
        receivingOff: receivingOff,
      );

      switch (await payouts.walletsForNetwork(BitcoinNetwork.mainnet)) {
        case Ok(:final value):
          expect(value.wallets, [btcWallet]);
        case Err(:final failure):
          fail('Unexpected failure: $failure');
      }
      expect(
        await payouts.receive(btcWallet, advance: false),
        _validMainnetBtc,
      );

      receivingOff.value = true;
      switch (await payouts.walletsForNetwork(BitcoinNetwork.mainnet)) {
        case Ok(:final value):
          expect(value.wallets, isEmpty);
        case Err(:final failure):
          fail('Unexpected failure: $failure');
      }
      expect(await payouts.receive(btcWallet, advance: false), isNull);

      receivingOff.value = false;
      switch (await payouts.walletsForNetwork(BitcoinNetwork.mainnet)) {
        case Ok(:final value):
          expect(value.wallets, [btcWallet]);
        case Err(:final failure):
          fail('Unexpected failure: $failure');
      }
    });
  });

  group('Buy payout gating', () {
    late _Orders orders;
    late _LimitOrders limitOrders;
    late _PayjoinPolicyAccess payjoinPolicy;
    late Exchange exchange;

    setUp(() {
      orders = _Orders();
      limitOrders = _LimitOrders();
      payjoinPolicy = _PayjoinPolicyAccess();
      when(() => limitOrders.getRate('CAD'))
          .thenAnswer((_) async => Ok(limitOrderRate(indexPrice: 50000)));
      when(payjoinPolicy.load).thenAnswer(
        (_) async => Ok(
          PayjoinPolicy(
            sendEnabled: true,
            receiveEnabled: false,
            buyEnabled: true,
            sellEnabled: true,
            minimumAmount: Sats.fromInt(10000),
            sessionLifetime: const Duration(hours: 1),
          ),
        ),
      );
      exchange = exchangeForTesting(
        orders: (_) => orders,
        limitOrders: limitOrders,
        getUserSummary: (_) async => Ok(buySummary),
      );
    });

    BuyWalletServices buyServices(ExchangePayoutWallets payouts) => (
      payouts: payouts,
      payjoinSessions: _PayjoinSessions(),
      payjoinReceiver: _PayjoinReceiver(),
      payjoinPolicy: payjoinPolicy,
      pollWallet: (_) async {},
      labelOrders: (_) async {},
      validateBitcoinAddress: (raw) async => raw.startsWith('bc1') ? raw : null,
    );

    test('offers only Liquid wallet and blocks Bitcoin receive when receivingOff is true', () async {
      final receivingOff = ValueNotifier<bool>(true);
      addTearDown(receivingOff.dispose);
      final calls = buyFlowCallsOf(
        exchange,
        buySession,
        buyServices(
          ExchangePayoutWallets(inventory, native, receivingOff: receivingOff),
        ),
      );

      final loaded = await calls.loadContext();
      expect(
        loaded,
        isA<ReadGot<BuyContext>>().having(
          (r) => r.value.wallets.map((w) => (w.walletId, w.rail)).toList(),
          'wallets',
          [('w-lq', BtcNetwork.liquid)],
        ),
      );
      expect(
        await calls.receiveAddress(
          const DestinationOptionAppWallet('w-btc', BtcNetwork.bitcoin),
        ),
        isA<Err<Destination, Failure>>().having(
          (e) => e.failure,
          'failure',
          isA<BuyReceiveAddressUnavailable>(),
        ),
      );
    });

    testWidgets(
      'Buy renders its existing no-wallet external address state without crashing and accepts a typed Bitcoin address when only a Bitcoin wallet exists',
      (tester) async {
        when(() => inventory.walletsForNetwork(LiquidNetwork.mainnet))
            .thenAnswer((_) async => Ok(walletSelectionForTesting(const [])));

        final receivingOff = ValueNotifier<bool>(true);
        addTearDown(receivingOff.dispose);
        final services = buyServices(
          ExchangePayoutWallets(inventory, native, receivingOff: receivingOff),
        );
        final bloc = BuyFlowBloc(
          calls: (session) => buyFlowCallsOf(exchange, session, services),
          session: buySession,
          accessChanges: const Stream.empty(),
        );
        addTearDown(bloc.close);

        await tester.runAsync(_settle);
        final entry = bloc.state;
        expect(
          entry,
          isA<BuyEntry>()
              .having((s) => s.open.context.wallets, 'wallets', isEmpty)
              .having((s) => s.selectedWallet, 'selectedWallet', isNull),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: const [
              ...ExchangeLocalizations.localizationsDelegates,
              ...bullUiLocalizationsDelegates,
            ],
            supportedLocales: ExchangeLocalizations.supportedLocales,
            home: BuyEntryView(
              entry: entry as BuyEntry,
              unit: BitcoinUnit.btc,
              payoutField: _payoutField,
              onEvent: bloc.add,
            ),
          ),
        );
        await tester.pump();

        final labels = ExchangeLocalizations.of(
          tester.element(find.byType(BuyEntryView)),
        );
        expect(find.text(labels.buyConfirmExternalWallet), findsOneWidget);
        expect(find.text(labels.buyEnterBitcoinAddress), findsOneWidget);

        bloc.add(const BuyAddressTyped(_validMainnetBtc));
        await tester.runAsync(_settle);
        expect(
          (bloc.state as BuyEntry).destination,
          isA<PickChosen<DestinationOption, Destination>>().having(
            (p) => p.value,
            'value',
            const DestinationAddress(BtcNetwork.bitcoin, _validMainnetBtc),
          ),
        );
      },
    );
  });

  group('Limit order payout gating', () {
    late _LimitOrders limitOrders;
    late Exchange exchange;

    setUp(() {
      limitOrders = _LimitOrders();
      when(() => limitOrders.getRate('CAD'))
          .thenAnswer((_) async => Ok(limitOrderRate()));
      exchange = exchangeForTesting(
        limitOrders: limitOrders,
        getUserSummary: (_) async => Ok(userSummary()),
        getDefaultWallets: () async => const Ok(DefaultWallets()),
        access: fixedAccessForTesting(
          const ExchangeAccessSignedIn(limitSession),
        ),
      );
    });

    test('offers only Liquid wallet and blocks Bitcoin receive when receivingOff is true', () async {
      final receivingOff = ValueNotifier<bool>(true);
      addTearDown(receivingOff.dispose);
      final calls = limitFlowCallsOf(
        exchange,
        limitSession,
        ExchangePayoutWallets(inventory, native, receivingOff: receivingOff),
      );

      final loaded = await calls.loadContext();
      expect(
        loaded,
        isA<ReadGot<LimitOrderContext>>().having(
          (r) => r.value.appWallets.map((w) => (w.walletId, w.rail)).toList(),
          'appWallets',
          [('w-lq', BtcNetwork.liquid)],
        ),
      );
      expect(
        await calls.receiveAddress(
          const DestinationOptionAppWallet('w-btc', BtcNetwork.bitcoin),
        ),
        isA<Err<Destination, Failure>>().having(
          (e) => e.failure,
          'failure',
          isA<LimitDestinationFailure>(),
        ),
      );
    });

    testWidgets(
      'Limit orders render their existing no-wallet state without crashing and allow Lightning payouts when only a Bitcoin wallet exists',
      (tester) async {
        when(() => inventory.walletsForNetwork(LiquidNetwork.mainnet))
            .thenAnswer((_) async => Ok(walletSelectionForTesting(const [])));

        final receivingOff = ValueNotifier<bool>(true);
        addTearDown(receivingOff.dispose);
        final bloc = LimitFlowBloc(
          calls: (session) => limitFlowCallsOf(
            exchange,
            session,
            ExchangePayoutWallets(
              inventory,
              native,
              receivingOff: receivingOff,
            ),
            parse: (text) async => LnAddressPaymentRequest(address: text),
          ),
          session: limitSession,
          accessChanges: const Stream.empty(),
        );
        addTearDown(bloc.close);

        await tester.runAsync(_settle);
        bloc.add(const LimitContinuePressed());
        await tester.runAsync(_settle);
        bloc.add(const LimitContinuePressed());
        await tester.runAsync(_settle);

        final destination = bloc.state;
        expect(
          destination,
          isA<LimitDestination>()
              .having((s) => s.open.context.appWallets, 'appWallets', isEmpty)
              .having(
                (s) => s.open.context.destinationOptions,
                'destinationOptions',
                isEmpty,
              ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: const [
              ...ExchangeLocalizations.localizationsDelegates,
              ...bullUiLocalizationsDelegates,
            ],
            supportedLocales: ExchangeLocalizations.supportedLocales,
            home: limitPageFor(
              destination,
              payoutField: _payoutField,
              onEvent: bloc.add,
              onFund: () {},
              onManageDefaultWallets: () {},
              onOpenKyc: () {},
            ),
          ),
        );
        await tester.pump();

        final labels = ExchangeLocalizations.of(
          tester.element(find.byType(Scaffold).last),
        );
        expect(find.byType(LimitDestinationView), findsOneWidget);
        expect(
          find.text(labels.limitOrdersManageDefaultWallets),
          findsOneWidget,
        );
        expect(
          find.text(labels.limitOrdersLightningAddressLabel),
          findsOneWidget,
        );

        bloc.add(
          const LimitDestinationChanged(PickTyped('ada@bullbitcoin.com')),
        );
        await tester.runAsync(_settle);
        expect(
          (bloc.state as LimitDestination).pick,
          isA<PickChosen<DestinationOption, Destination>>().having(
            (p) => p.value,
            'value',
            const DestinationAddress(
              BtcNetwork.lightning,
              'ada@bullbitcoin.com',
            ),
          ),
        );
      },
    );
  });
}
