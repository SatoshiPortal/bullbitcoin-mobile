import 'package:transactions_pages/transactions_pages.dart';
import 'package:bitcoin_price/testing.dart';

import 'dart:async';
import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:label_editor/label_editor.dart' show LabelEditorLocalizations;
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mempool/mempool.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart'
    show PaymentAnimationPreferencesReader, PreferencesFailure;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, Err, LiquidNetwork, Network, Ok, Result;
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:secrets/testing.dart' show walletRegistrationForTesting;
import 'package:swaps/order_swaps.dart'
    show OrderSwapLocalStatus, OrderSwapNetwork;
import 'package:swaps/swaps.dart';
import 'package:transactions/routes.dart'
    show
        PendingBroadcast,
        PendingBroadcastStage,
        PendingOrder,
        TransactionDetailsTarget,
        TransactionsNavigation,
        TransactionsRoute;
import 'package:transactions/setup.dart' show TransactionUiActions;
import 'package:transactions/src/widgets/transaction_details_body.dart';
import 'package:transactions/src/widgets/transaction_history_entry.dart';
import 'package:transactions/testing.dart';

import 'presentation/animation_fixtures.dart';

// BullTopBar renders its title in uppercase.
Finder _barTitle(String text) => find.text(text.toUpperCase());

class _FakeDetailsCubit extends Cubit<TransactionDetailsState>
    implements TransactionDetailsCubit {
  _FakeDetailsCubit(super.initialState);

  int refreshes = 0;
  Completer<void>? refreshGate;
  Completer<void>? orderRetryGate;
  int payjoinRetries = 0;
  int orderRefreshes = 0;
  int orderCancels = 0;

  /// What the next refresh or cancel answers; the order on screen when null.
  Result<Order, TransactionFailure>? orderActionAnswer;

  Result<Order, TransactionFailure>? _orderAction() {
    final order = state.transaction?.order;
    return orderActionAnswer ?? (order == null ? null : Ok(order));
  }

  @override
  Future<Result<Order, TransactionFailure>?> refreshOrderPrice() async {
    orderRefreshes++;
    return _orderAction();
  }

  @override
  Future<Result<Order, TransactionFailure>?> cancelOrder() async {
    orderCancels++;
    return _orderAction();
  }

  final savedNotes = <String>[];
  final deletedNotes = <int>[];
  final loaded = <(String, String)>[];

  @override
  Future<void> initByWalletTxId(
    String txId, {
    required String walletId,
  }) async => loaded.add((txId, walletId));

  @override
  Future<Result<bool, TransactionFailure>>
  canBroadcastPayjoinOriginalTx() async =>
      Ok(state.payjoin?.canManuallyBroadcastOriginal ?? false);

  @override
  Future<void> refresh() async {
    refreshes++;
    if (refreshGate case final gate?) await gate.future;
  }

  @override
  Future<Set<String>> fetchDistinctLabels() async => const {};

  @override
  Future<Result<Null, TransactionFailure>> saveTransactionLabel(
    String note,
  ) async {
    savedNotes.add(note);
    return const Ok(null);
  }

  @override
  Future<Result<void, TransactionFailure>> deleteTransactionNote(
    Label note,
  ) async {
    deletedNotes.add(note.id);
    return const Ok(null);
  }

  final loadedOrders = <String>[];

  @override
  void showOrder(Order order) =>
      emit(state.copyWith(transaction: Transaction(order: order)));

  @override
  Future<void> initByOrderId(String orderId) async => loadedOrders.add(orderId);

  @override
  Future<void> retryOrderDetails() async {
    setOrderDetailsStatus(OrderDetailsStatus.loading);
    await orderRetryGate?.future;
    setOrderDetailsStatus(OrderDetailsStatus.complete);
  }

  void setOrderDetailsStatus(OrderDetailsStatus status) =>
      emit(state.copyWith(orderDetailsStatus: status));

  /// Intercepted by name so this test compiles against the previous head, where
  /// the details cubit does not own the retry yet: the pointer to the new
  /// action must not leak into the Red run.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #retryPayjoinProposal) {
      payjoinRetries++;
      return true;
    }
    return super.noSuchMethod(invocation);
  }
}

class _FakeStatusCubit extends Cubit<TransactionStatusState>
    implements TransactionStatusCubit {
  _FakeStatusCubit(super.initialState);

  final observed = <TransactionSettlementTarget?>[];

  @override
  void observeSettlement(TransactionSettlementTarget? target) =>
      observed.add(target);

  @override
  Future<void> loadPreference() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockWatchSettlement extends Mock
    implements WatchSettlementTransactionUsecase {}

class _MockMempoolLinks extends Mock implements MempoolLinks {}

class _AnimationsOn implements PaymentAnimationPreferencesReader {
  @override
  Future<Result<bool, PreferencesFailure>> readShowPaymentAnimations() async =>
      const Ok(true);
}

class _MockActions {
  static int homes = 0;
  static int exchanges = 0;
  static int claims = 0;

  /// The addresses shown through the app's address viewer.
  static final viewed = <String>[];

  static TransactionUiActions actions({
    BullShareIdentifier? shareIdentifier,
    ({String magnitude, String code})? Function(BuildContext, int)?
    watchFiatAmount,
  }) => TransactionUiActions(
    watchFiatQuote: watchFiatAmount,
    openExchange: (_) => exchanges++,
    openWalletHome: (context) {
      homes++;
      context.go('/home');
    },
    openReceive: (_) {},
    openBuy: (_) {},
    refreshWallets: (_) async {},
    accelerateOrder: (_, _) => const SizedBox.shrink(),
    withdrawInstantly: (_, _) {},
    showReceipt: (_, _) {},
    claimVoucher: (_, _) async => claims++,
    reviewOrder: (_, _) async {},
    shareIdentifier: shareIdentifier,
    accelerateWalletTransaction: (_, _) {},
    orderSwapUnderReview: (_) => const SizedBox.shrink(),
    addressViewer: (address, {required style, required color}) {
      viewed.add(address);
      return Text(address, style: style.copyWith(color: color));
    },
  );
}

void main() {
  late _FakeDetailsCubit details;
  late _FakeStatusCubit status;
  late List<String> polls;

  Transaction pendingSend() => Transaction(walletTransaction: walletTx('tx'));

  Transaction refundableSwap() => Transaction(
    swap: Swap.chain(
      id: 'chain',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.refundable,
      network: BitcoinNetwork.testnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'source',
      paymentAddress: 'address',
      paymentAmount: 1000,
      sendTxid: 'lockup',
    ),
  );

  Future<void> pump(
    WidgetTester tester, {
    Transaction? transaction,
    TransactionDetailsState? detailsState,
    bool? animationsEnabled = true,
    String query = '?returnHome=true',
    String path = '/transaction/tx',
    TransactionStatusState? statusState,
    Object? extra,
    SettlementPoll? pollOverride,
    Size size = const Size(800, 1600),
    double textScale = 1,
    bool reducedMotion = false,
    Locale? locale,
    bool routeBelow = false,
    bool fromHistory = false,
    AppThemeType theme = AppThemeType.dark,
    EdgeInsets? safeInsets,
    TransactionStatusCubit? statusOverride,
    BullShareIdentifier? shareIdentifier,
    MempoolLinks? mempoolLinks,
    ({String magnitude, String code})? Function(BuildContext, int)?
    watchFiatAmount,
    bool showAmounts = false,
  }) async {
    details = _FakeDetailsCubit(
      detailsState ??
          TransactionDetailsState(transaction: transaction ?? pendingSend()),
    );
    status = _FakeStatusCubit(
      statusState ??
          TransactionStatusState(animationsEnabled: animationsEnabled),
    )..observed.clear();
    polls = [];
    _MockActions.homes = 0;
    _MockActions.exchanges = 0;
    _MockActions.claims = 0;
    _MockActions.viewed.clear();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget buildDetails(BuildContext context, GoRouterState route) =>
        MultiBlocProvider(
          providers: [
            BlocProvider<TransactionDetailsCubit>.value(value: details),
            BlocProvider<TransactionStatusCubit>.value(
              value: statusOverride ?? status,
            ),
          ],
          child: TransactionDetailsView(
            actions: _MockActions.actions(
              shareIdentifier: shareIdentifier,
              watchFiatAmount: watchFiatAmount,
            ),
            pollSettlement:
                pollOverride ??
                (walletId, {required isActive}) async {
                  polls.add(walletId);
                },
          ),
        );
    final router = GoRouter(
      initialLocation: routeBelow || fromHistory ? '/below' : '$path$query',
      initialExtra: extra,
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, _) => const Scaffold(body: Text('home')),
        ),
        GoRoute(
          path: '/other',
          builder: (context, _) => const Scaffold(body: Text('other')),
        ),
        // A screen from which the details are pushed, as a flow that pushes
        // them above its own route does.
        GoRoute(
          path: '/below',
          builder: (context, _) => Scaffold(
            body: fromHistory
                ? TransactionHistoryEntry(
                    transaction ?? pendingSend(),
                    onDetailsClosed: () {},
                    walletScoped: true,
                  )
                : TextButton(
                    onPressed: () =>
                        context.push('/transaction/tx$query', extra: extra),
                    child: const Text('below'),
                  ),
          ),
        ),
        for (final route in [
          TransactionsRoute.transactionDetails,
          TransactionsRoute.swapTransactionDetails,
          TransactionsRoute.orderSwapTransactionDetails,
          TransactionsRoute.orderTransactionDetails,
        ])
          GoRoute(name: route.name, path: route.path, builder: buildDetails),
      ],
    );
    addTearDown(router.dispose);
    addTearDown(details.close);
    addTearDown(status.close);
    await tester.pumpWidget(
      MaterialApp.router(
        locale: locale,
        routerConfig: router,
        builder: (context, child) {
          final content = MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: reducedMotion,
              padding: safeInsets,
              viewPadding: safeInsets,
            ),
            child: child ?? const SizedBox.shrink(),
          );
          final amounts = showAmounts
              ? BullAmountScope(
                  snapshot: const BullAmountSnapshot(
                    unit: BitcoinUnit.sats,
                    hideAmounts: false,
                    isReady: true,
                  ),
                  writeUnit: (_) async => false,
                  child: content,
                )
              : content;
          final priced = MultiBlocProvider(
            providers: [BitcoinPriceFixture.prices()],
            child: amounts,
          );
          return mempoolLinks == null
              ? priced
              : RepositoryProvider<MempoolLinks>.value(
                  value: mempoolLinks,
                  child: priced,
                );
        },
        theme: AppTheme.themeData(theme),
        localizationsDelegates: const [
          ...TransactionsLocalizations.localizationsDelegates,
          TransactionsLocalizations.delegate,
          LabelEditorLocalizations.delegate,
          bullUiLocalizationsDelegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: TransactionsLocalizations.supportedLocales,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Finder button(String label) => find.byWidgetPredicate(
    (widget) =>
        widget is BullButton &&
        widget.label.toLowerCase() == label.toLowerCase(),
  );

  final detailsBody = find.byType(TransactionDetailsBody);

  testWidgets('Add note is filled above outlined acceleration', (tester) async {
    await pump(
      tester,
      query: '?walletId=wallet&view=details',
      animationsEnabled: false,
      detailsState: TransactionDetailsState(
        wallet: walletRegistrationForTesting(
          id: 'wallet',
          network: BitcoinNetwork.testnet,
          signer: WalletSigner.local,
        ),
        transaction: Transaction(
          walletTransaction: walletTx('tx').copyWith(isRbf: true),
        ),
      ),
    );
    final add = button('Add note');
    final accelerate = button('Speed up');
    expect(tester.widget<BullButton>(add).outlined, isFalse);
    expect(tester.widget<BullButton>(accelerate).outlined, isTrue);
    expect(
      tester.getRect(add).bottom,
      lessThan(tester.getRect(accelerate).top),
    );
  });

  testWidgets('a SPEI payout shows its tracking key and opens its receipt', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final opened = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      opened.add((call.arguments as Map)['url']);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final order = fiatOnlyPayOrder() as FiatPaymentOrder;
    Future<void> show(String? cepLink) => pump(
      tester,
      query: '?view=details',
      animationsEnabled: false,
      transaction: Transaction(
        order: order.copyWith(claveDeRastreo: 'BB123', cepLink: cepLink),
      ),
    );

    await show('http://cep.example/1');
    expect(find.text('BB123'), findsOneWidget);
    expect(find.text('See CEP receipt'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await show('https://cep.example/1');
    await tester.ensureVisible(find.text('See CEP receipt'));
    await tester.tap(find.text('See CEP receipt'));
    await tester.pump();
    expect(opened, ['https://cep.example/1']);
  });

  testWidgets('orders show only their creation date', (tester) async {
    final created = DateTime(2026, 12, 1, 9);
    await pump(
      tester,
      query: '?view=details',
      animationsEnabled: false,
      transaction: Transaction(
        order: buyOrder().copyWith(
          createdAt: created,
          sentAt: DateTime(2026, 12, 2, 9),
          completedAt: DateTime(2026, 12, 3, 9),
        ),
      ),
    );
    expect(find.text('Date'), findsOneWidget);
    expect(find.textContaining('Dec 1, 2026'), findsOneWidget);
    expect(find.textContaining('Dec 2, 2026'), findsNothing);
    expect(find.textContaining('Dec 3, 2026'), findsNothing);
    expect(find.text('Completed at'), findsNothing);
  });

  testWidgets('partial order details stay visible through loading and Retry', (
    tester,
  ) async {
    await pump(
      tester,
      path: '/transaction/order/pay',
      query: '?view=details',
      animationsEnabled: false,
      detailsState: TransactionDetailsState(
        transaction: Transaction(order: fiatOnlyPayOrder()),
        orderDetailsStatus: OrderDetailsStatus.loading,
      ),
    );
    final loading = find.text('Loading full order details…');
    final offline = find.text('Full order details unavailable offline');
    final date = find.text('Date');
    expect(date, findsOneWidget);
    expect(loading, findsOneWidget);
    expect(tester.getTopLeft(loading).dx, tester.getTopLeft(date).dx);
    final shimmer = find.descendant(
      of: detailsBody,
      matching: find.byType(BullShimmerLine),
    );
    expect(shimmer, findsOneWidget);
    expect(tester.getTopLeft(shimmer).dx, tester.getTopLeft(date).dx);
    expect(tester.widget<BullShimmerLine>(shimmer).padding, EdgeInsets.zero);

    details.setOrderDetailsStatus(OrderDetailsStatus.complete);
    await tester.pump();
    expect(date, findsOneWidget);
    expect(loading, findsNothing);

    details.setOrderDetailsStatus(OrderDetailsStatus.failedOffline);
    await tester.pump();
    expect(date, findsOneWidget);
    expect(offline, findsOneWidget);
    final retry = Completer<void>();
    details.orderRetryGate = retry;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(offline, findsNothing);
    expect(loading, findsOneWidget);
    retry.complete();
    await tester.pump();
    expect(date, findsOneWidget);
    expect(loading, findsNothing);
    expect(offline, findsNothing);
  });

  testWidgets('external swap heroes debit the amount for the payout rail', (
    tester,
  ) async {
    final boltz = Swap.chain(
      id: 'external',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.completed,
      network: BitcoinNetwork.testnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'source',
      paymentAddress: 'lockup',
      paymentAmount: 1000,
      expectedOnchainAmount: 992,
      fees: const SwapFees(claimFee: 3),
    );
    for (final (payment, amount) in [
      (Transaction(swap: boltz), '1,000'),
      (Transaction(orderSwap: orderSwap()), '1,000'),
      (
        Transaction(orderSwap: orderSwap(out: OrderSwapNetwork.lightning)),
        '990',
      ),
    ]) {
      await pump(
        tester,
        transaction: payment,
        animationsEnabled: false,
        showAmounts: true,
      );
      final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
      expect(hero.sign, BullAmountSign.debit);
      expect(hero.amount, amount);
    }
  });

  testWidgets('the details say refunded only once our refund exists', (
    tester,
  ) async {
    final swap = (refundableSwap().swap as ChainSwap).copyWith(
      status: SwapStatus.refunded,
    );
    await pump(
      tester,
      transaction: Transaction(swap: swap),
      animationsEnabled: false,
    );
    expect(find.text('Refund in progress'), findsOneWidget);
    expect(find.text('Refunded'), findsNothing);
  });

  testWidgets('internal Boltz source row includes the send network fee', (
    tester,
  ) async {
    final swap = (refundableSwap().swap as ChainSwap).copyWith(
      status: SwapStatus.completed,
      receiveWalletId: 'destination',
      paymentAmount: 50327,
      fees: const SwapFees(lockupFee: 17, claimFee: 3),
    );
    await pump(
      tester,
      transaction: Transaction(swap: swap),
      animationsEnabled: false,
      showAmounts: true,
    );
    expect(find.text('−50,344 SATS', findRichText: true), findsOneWidget);
    expect(find.text('Fees'), findsOneWidget);
    await tester.tap(find.text('−20 SATS', findRichText: true));
    await tester.pumpAndSettle();
    final sheet = tester.widget<BullFeeSheet>(find.byType(BullFeeSheet));
    expect(sheet.rows.map((line) => line.value), ['−17 sats', '−3 sats']);
    expect(sheet.total.label, 'Total fees');
    expect(sheet.total.value, '−20 sats');
    expect(sheet.rows.map((line) => line.detail), [null, null]);
    expect(sheet.total.detail, isNull);
  });

  testWidgets('a Boltz swap names the provider rate and prices every fee', (
    tester,
  ) async {
    final swap = (refundableSwap().swap as ChainSwap).copyWith(
      status: SwapStatus.pending,
      sendTxid: null,
      receiveWalletId: 'destination',
      paymentAmount: 100000,
      fees: const SwapFees(lockupFee: 17, claimFee: 23, boltzPercent: 0.25),
    );
    await pump(
      tester,
      transaction: Transaction(swap: swap),
      animationsEnabled: false,
      showAmounts: true,
      watchFiatAmount: (_, sats) => (magnitude: '$sats.00', code: 'CAD'),
    );
    expect(find.text('290.00 CAD'), findsNothing);
    await tester.tap(find.textContaining('290 SATS', findRichText: true));
    await tester.pumpAndSettle();
    final sheet = tester.widget<BullFeeSheet>(find.byType(BullFeeSheet));
    expect(sheet.rows.map((line) => (line.value, line.detail)), [
      ('−17 sats', '17.00 CAD'),
      ('−23 sats', '23.00 CAD'),
      ('−250 sats', '250.00 CAD'),
    ]);
    expect(sheet.rows.last.label, 'Swap fee (0.25%)');
    expect(sheet.total.detail, '290.00 CAD');
    expect(sheet.afterTotal.map((line) => line.detail), everyElement(isNull));
  });

  testWidgets(
    'a Lightning send reconciles lockup, fees and wallet debit in one sheet',
    (tester) async {
      final swap = Swap.lnSend(
        id: 'lightning',
        keyIndex: 0,
        type: SwapType.liquidToLightning,
        status: SwapStatus.completed,
        network: LiquidNetwork.testnet,
        creationTime: DateTime.utc(2026),
        sendWalletId: 'source',
        invoice: thousandSatInvoice,
        paymentAddress: 'lockup',
        paymentAmount: 1034,
        sendTxid: 'funding',
        fees: const SwapFees(lockupFee: 27, boltzFee: 35),
      );
      await pump(
        tester,
        transaction: Transaction(
          swap: swap,
          walletTransaction: walletTx('funding', walletId: 'source').copyWith(
            network: LiquidNetwork.testnet,
            amountSat: 1034,
            feeSat: 27,
          ),
        ),
        animationsEnabled: false,
        showAmounts: true,
      );
      expect(
        tester.widget<BullAmountHero>(find.byType(BullAmountHero)).amount,
        '1,000',
      );
      expect(find.text('Fees'), findsOneWidget);
      await tester.tap(find.text('−61 SATS', findRichText: true));
      await tester.pumpAndSettle();
      final sheet = tester.widget<BullFeeSheet>(find.byType(BullFeeSheet));
      expect(sheet.rows.map((line) => line.value), ['−27 sats', '−34 sats']);
      expect(sheet.total.value, '−61 sats');
      expect(sheet.afterTotal.map((line) => (line.label, line.value)), [
        ('Amount sent to swap', '−1,034 sats'),
        ('Total sent', '−1,061 sats'),
      ]);
    },
  );

  testWidgets('a settled Payjoin sender shows principal and own fee share', (
    tester,
  ) async {
    await pump(
      tester,
      animationsEnabled: false,
      showAmounts: true,
      transaction: Transaction(
        payjoin: senderSession(PayjoinStatus.proposed, txId: 'proposal'),
        walletTransaction: walletTx(
          'proposal',
          confirmed: true,
        ).copyWith(amountSat: 49980, feeSat: 120),
      ),
    );
    final hero = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
    expect(hero.sign, BullAmountSign.debit);
    expect(hero.amount, '50,000');
    expect(find.text('−100 SATS', findRichText: true), findsOneWidget);
  });

  for (final (source, payout, historical, explorer)
      in <(OrderSwapNetwork, OrderSwapNetwork, Network, Network?)>[
        (
          OrderSwapNetwork.bitcoin,
          OrderSwapNetwork.liquid,
          BitcoinNetwork.testnet,
          LiquidNetwork.testnet,
        ),
        (
          OrderSwapNetwork.liquid,
          OrderSwapNetwork.bitcoin,
          LiquidNetwork.mainnet,
          BitcoinNetwork.mainnet,
        ),
        (
          OrderSwapNetwork.bitcoin,
          OrderSwapNetwork.liquid,
          BitcoinNetwork.regtest,
          LiquidNetwork.regtest,
        ),
      ]) {
    testWidgets(
      'order-swap payout opens the correct explorer for $historical',
      (tester) async {
        const launcher = MethodChannel('plugins.flutter.io/url_launcher');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(launcher, (_) async => true);
        addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
        final record = orderSwap(
          input: source,
          out: payout,
          network: historical,
        );
        final links = _MockMempoolLinks();
        if (explorer != null) {
          when(
            () => links.address(record.destination, network: explorer),
          ).thenAnswer(
            (_) async => Ok(
              Uri.https('explorer.example', '/address/${record.destination}'),
            ),
          );
        }
        await pump(
          tester,
          animationsEnabled: false,
          transaction: Transaction(orderSwap: record),
          shareIdentifier: (_, _) async => const Ok(null),
          mempoolLinks: links,
        );
        await tester.tap(find.text(record.destination));
        await tester.pumpAndSettle();
        expect(find.byType(BullSheetContent), findsOneWidget);
        expect(
          find.widgetWithText(SelectableText, record.destination),
          findsOneWidget,
        );
        final explorerAction = find.text('View in explorer');
        if (explorer == null) {
          expect(explorerAction, findsNothing);
        } else {
          await tester.tap(explorerAction);
          await tester.pumpAndSettle();
          verify(() => links.address(record.destination, network: explorer))
              .called(1);
        }
      },
    );
  }

  testWidgets('a Lightning payout never shows its payin address', (
    tester,
  ) async {
    const fundingAddress = 'payin-address';
    final record = orderSwap(out: OrderSwapNetwork.lightning);
    await pump(
      tester,
      animationsEnabled: false,
      transaction: Transaction(
        orderSwap: record,
        walletTransaction: walletTx('payin', walletId: 'source').copyWith(
          outputs: [
            TransactionOutput.bitcoin(
              txId: 'payin',
              vout: 0,
              isOwn: false,
              scriptPubkey: Uint8List(0),
              address: fundingAddress,
            ),
          ],
        ),
      ),
    );
    expect(find.text(fundingAddress), findsNothing);
    expect(find.text(record.destination), findsOneWidget);
    expect(find.text('Lightning invoice'), findsOneWidget);
  });

  for (final fromHistory in [false, true]) {
    testWidgets('shares a txid only from its sheet (history=$fromHistory)', (
      tester,
    ) async {
      final shared = <String>[];
      final txid = '01234567' * 8;
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx(txid)
              .copyWith(network: BitcoinNetwork.regtest),
        ),
        animationsEnabled: false,
        fromHistory: fromHistory,
        shareIdentifier: (_, value) async {
          shared.add(value);
          return const Ok(null);
        },
      );
      if (fromHistory) {
        await tester.tap(find.byType(TransactionHistoryEntry));
        await tester.pumpAndSettle();
      }
      final header = find.byType(TransactionDetailsTopBar);
      expect(header, findsOneWidget);
      expect(
        find.descendant(of: header, matching: find.byTooltip('Share')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: header,
          matching: find.byTooltip(fromHistory ? 'Close' : 'Back'),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.byWidgetPredicate(
          (widget) => widget is BullTextLink && widget.text == txid,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BullSheetContent), findsOneWidget);
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(shared, [txid]);
    });
  }

  testWidgets('shares the reviewed address from its identifier sheet', (
    tester,
  ) async {
    final shared = <String>[];
    const address = 'bc1qreviewedrecipientaddress';
    await pump(
      tester,
      query: '?walletId=w1&returnHome=true&view=details',
      extra: PendingBroadcast(
        walletId: 'w1',
        isLiquid: false,
        recipient: address,
      ),
      detailsState: const TransactionDetailsState(),
      shareIdentifier: (_, value) async {
        shared.add(value);
        return const Ok(null);
      },
    );
    expect(find.byTooltip('Share'), findsNothing);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is BullTextLink && widget.text == address,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BullSheetContent), findsOneWidget);
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(shared, [address]);
  });

  testWidgets(
    'Liquid Details copies the external recipient, never the change',
    (tester) async {
      const standard = 'ert1recipientstandardaddress';
      const confidential = 'el1reviewedconfidentialaddress';
      const change = 'el1walletchangeaddress';
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.arguments case {'text': final String value}
            when call.method == 'Clipboard.setData') {
          copied.add(value);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final payment = Transaction(
        walletTransaction: walletTx('tx', walletId: 'w1').copyWith(
          network: LiquidNetwork.regtest,
          outputs: [
            TransactionOutput.liquid(
              txId: 'tx',
              vout: 0,
              isOwn: true,
              value: BigInt.from(8000),
              scriptPubkey: 'change-script',
              address: change,
            ),
            const TransactionOutput.liquid(
              txId: 'tx',
              vout: 1,
              isOwn: false,
              value: null,
              scriptPubkey: 'recipient-script',
              address: standard,
            ),
          ],
        ),
      );
      final pending = PendingBroadcast(
        walletId: 'w1',
        isLiquid: true,
        recipient: confidential,
      )..broadcast('tx');
      for (final (extra, address) in [
        (null, standard),
        (pending, confidential),
      ]) {
        await pump(
          tester,
          transaction: payment,
          animationsEnabled: false,
          query: '?walletId=w1&view=details',
          extra: extra,
          shareIdentifier: (_, _) async => const Ok(null),
        );
        expect(
          find.byWidgetPredicate(
            (widget) => widget is BullTextLink && widget.text == change,
          ),
          findsNothing,
        );
        await tester.tap(
          find.byWidgetPredicate(
            (widget) => widget is BullTextLink && widget.text == address,
          ),
        );
        await tester.pumpAndSettle();
        final sheet = tester.widget<BullSheetContent>(
          find.byType(BullSheetContent),
        );
        expect(find.widgetWithText(SelectableText, address), findsOneWidget);
        expect(sheet.title, extra == null ? 'Non-private address' : 'Address');
        await tester.tap(find.text('Copy'));
        // The copy confirmation schedules its own dismissal.
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      }
      expect(copied, [standard, confidential]);
    },
  );

  testWidgets('an order reference copies directly without a share action', (
    tester,
  ) async {
    final shared = <String>[];
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments case {'text': final String value}
          when call.method == 'Clipboard.setData') {
        copied.add(value);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final order = buyOrder().copyWith(orderNumber: 645320791);
    await pump(
      tester,
      animationsEnabled: false,
      transaction: Transaction(order: order),
      shareIdentifier: (_, value) async {
        shared.add(value);
        return const Ok(null);
      },
    );
    expect(find.byTooltip('Share'), findsNothing);
    await tester.longPress(find.text(order.orderNumber.toString()));
    await tester.pump();
    expect(copied, [order.orderNumber.toString()]);
    expect(shared, isEmpty);
    expect(find.byType(BullSheetContent), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  for (final isOrder in [false, true]) {
    testWidgets(
      'typed swap destination first scene after loading (order=$isOrder)',
      (tester) async {
        final txid = 'linked-lockup';
        final boltz = Swap.lnSend(
          id: 'boltz',
          keyIndex: 0,
          type: SwapType.bitcoinToLightning,
          status: SwapStatus.pending,
          network: BitcoinNetwork.testnet,
          creationTime: DateTime.utc(2026),
          sendWalletId: 'wallet',
          invoice: 'invoice-fixture',
          paymentAddress: 'test-address',
          paymentAmount: 1000,
          sendTxid: txid,
        );
        final order = orderSwap(payinTxId: txid);
        await pump(
          tester,
          routeBelow: true,
          detailsState: const TransactionDetailsState(),
        );
        unawaited(
          TransactionsNavigation.openDetails(
            tester.element(find.text('below')),
            isOrder
                ? TransactionDetailsTarget.orderSwap(order.localId)
                : TransactionDetailsTarget.swap(boltz.id, walletId: 'wallet'),
            returnHome: true,
            provenBroadcastIsLiquid: false,
          ),
        );
        final transition = find.byType(BullPaymentTransition);
        final scene = find.byType(BullPaymentAnimation);
        for (var frame = 0; frame < 3; frame++) {
          await tester.pump();
          expect(transition, findsNothing);
          expect(scene, findsNothing);
        }
        expect(find.byType(TransactionDetailsView), findsOneWidget);

        // Resolve the typed row with its on-chain transaction already present.
        // The underlying wallet row must never win scene selection.
        details.emit(
          TransactionDetailsState(
            transaction: Transaction(
              walletTransaction: walletTx(txid),
              swap: isOrder ? null : boltz,
              orderSwap: isOrder ? order : null,
            ),
          ),
        );
        final expected = isOrder
            ? BullPaymentNetwork.exchange
            : BullPaymentNetwork.lightning;
        for (var frame = 0; frame < 3; frame++) {
          await tester.pump();
          expect(
            tester.widget<BullPaymentTransition>(transition).network,
            expected,
          );
          expect(tester.widget<BullPaymentAnimation>(scene).network, expected);
        }
      },
    );
  }

  for (final (language, statusLabel, detailsLabel) in [
    ('en', 'Status', 'Details'),
    ('fr', 'Statut', 'Détails'),
    ('es', 'Estado', 'Detalles'),
  ]) {
    testWidgets('payment view uses the status label in $language', (
      tester,
    ) async {
      await pump(tester, locale: Locale(language));
      expect(button(statusLabel), findsNothing);
      expect(button(detailsLabel), findsOneWidget);
      await tester.tap(button(detailsLabel));
      await tester.pump();
      expect(button(statusLabel), findsOneWidget);
    });
  }

  testWidgets('broadcast keeps its scene and switch across observation', (
    tester,
  ) async {
    await pump(
      tester,
      query: '?walletId=w1',
      extra: (txId: 'tx', walletId: 'w1', isLiquid: false),
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
    );
    final transition = find.byType(BullPaymentTransition);
    final switcher = button('Details');
    expect(switcher, findsOneWidget);
    final oldState = tester.state(transition);
    final sceneRect = tester.getRect(transition);
    final switchRect = tester.getRect(switcher);
    details.emit(TransactionDetailsState(transaction: pendingSend()));
    await tester.pump();
    expect(tester.state(transition), same(oldState));
    expect(tester.getRect(transition), sceneRect);
    expect(tester.getRect(switcher), switchRect);
  });

  for (final animated in [true, false]) {
    testWidgets('broadcast intent prevents a preference flash: $animated', (
      tester,
    ) async {
      await pump(
        tester,
        query: animated ? '?walletId=w1' : '?walletId=w1&view=details',
        extra: (txId: 'tx', walletId: 'w1', isLiquid: false),
        animationsEnabled: null,
        detailsState: const TransactionDetailsState(
          failure: TransactionNotFoundFailure(),
        ),
      );
      expect(
        find.byType(BullPaymentTransition),
        animated ? findsOneWidget : findsNothing,
      );
      expect(find.byType(AppBar), animated ? findsNothing : findsOneWidget);
      expect(
        animated ? find.text('PAYMENT SENT') : find.byType(BullDetailsSkeleton),
        findsOneWidget,
      );
      status.emit(TransactionStatusState(animationsEnabled: animated));
      await tester.pump();
      expect(
        find.byType(BullPaymentTransition),
        animated ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('waiting selector fits a narrow screen with enlarged text', (
    tester,
  ) async {
    await pump(
      tester,
      size: const Size(320, 700),
      textScale: 2,
      query: '?walletId=w1',
      extra: (txId: 'tx', walletId: 'w1', isLiquid: false),
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(button('Status'), findsNothing);
    expect(button('Details'), findsOneWidget);
    await tester.tap(button('Details'));
    await tester.pump();
    expect(find.byType(BullDetailsSkeleton), findsOneWidget);
    expect(button('Status'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('a send announced before its broadcast', () {
    /// The steps the scene has completed; null when it tracks none.
    int? completed(WidgetTester tester) => tester
        .widget<BullPaymentTransition>(find.byType(BullPaymentTransition))
        .progress
        ?.completed;

    testWidgets('waits at signing with both views, without polling', (
      tester,
    ) async {
      final pending = PendingBroadcast(walletId: 'w1', isLiquid: false);
      await pump(
        tester,
        query: '?walletId=w1&returnHome=true',
        extra: pending,
        detailsState: const TransactionDetailsState(),
      );

      expect(find.text('SENDING PAYMENT…'), findsOneWidget);
      expect(completed(tester), 0);
      expect(button('Details'), findsOneWidget);
      await tester.tap(button('Details'));
      await tester.pump();
      expect(find.text('Waiting for the transaction'), findsWidgets);
      // Nothing to look for until the broadcast names the transaction.
      await tester.pump(const Duration(seconds: 5));
      expect(polls, isEmpty);
      expect(details.loaded, isEmpty);
    });

    testWidgets('its details show what the review proved at once', (
      tester,
    ) async {
      final pending = PendingBroadcast(
        walletId: 'w1',
        isLiquid: false,
        amountSat: 50000,
        feeSat: 420,
        recipient: 'bc1qrecipient',
        fromWallet: 'Secure Bitcoin',
      );
      await pump(
        tester,
        query: '?walletId=w1&returnHome=true&view=details',
        extra: pending,
        detailsState: const TransactionDetailsState(),
      );

      // The page of any sent transaction's details: its headline and amount
      // above the rows, its close button instead of a bare back arrow.
      expect(detailsBody, findsOneWidget);
      expect(_barTitle('Bitcoin payment'), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      // The status row, not the Status | Details switch below.
      expect(find.text('Status'), findsOneWidget);
      expect(find.text('Waiting for the transaction'), findsWidgets);
      expect(find.text('Amount sent'), findsNothing);
      expect(find.text('Fees'), findsOneWidget);
      // The recipient reads as on any sent transaction: the address viewer
      // shortens it, the copy action keeps the whole address.
      expect(find.text('Address'), findsOneWidget);
      expect(find.text('Recipient Address'), findsNothing);
      expect(find.text('bc1qrecipient'), findsOneWidget);
      expect(find.text('From wallet'), findsOneWidget);
      expect(find.text('Secure Bitcoin'), findsOneWidget);
      // The transaction id only comes with the broadcast.
      expect(find.text('Transaction ID'), findsNothing);
      // The rows keep the order of the full details.
      final labels = ['From wallet', 'Address', 'Status', 'Fees'];
      final tops = [
        for (final label in labels) tester.getTopLeft(find.text(label)).dy,
      ];
      expect(tops, [...tops]..sort());
    });

    testWidgets('continues with the transaction the broadcast returns', (
      tester,
    ) async {
      final pending = PendingBroadcast(walletId: 'w1', isLiquid: false);
      await pump(
        tester,
        query: '?walletId=w1&returnHome=true',
        extra: pending,
        detailsState: const TransactionDetailsState(),
      );
      final scene = tester.state(find.byType(BullPaymentTransition));

      pending.broadcast('tx');
      await tester.pump();

      expect(details.loaded, [('tx', 'w1')]);
      expect(completed(tester), 1);
      expect(find.text('SENDING PAYMENT…'), findsNothing);
      expect(find.text('PAYMENT SENT'), findsOneWidget);
      // The same scene moves on: no new page, no restart.
      expect(tester.state(find.byType(BullPaymentTransition)), same(scene));
      await tester.pump(const Duration(milliseconds: 50));
      expect(polls, ['w1']);
    });

    testWidgets('a transaction not found yet keeps waiting, not an error', (
      tester,
    ) async {
      final pending = PendingBroadcast(
        walletId: 'w1',
        isLiquid: false,
        amountSat: 50000,
        fromWallet: 'Secure Bitcoin',
      );
      await pump(
        tester,
        query: '?walletId=w1&returnHome=true&view=details',
        extra: pending,
        detailsState: const TransactionDetailsState(),
      );
      pending.broadcast('tx');
      await tester.pump();
      // The wallet has not indexed the broadcast yet.
      details.emit(
        const TransactionDetailsState(failure: TransactionNotFoundFailure()),
      );
      await tester.pump();

      expect(find.text('Could not load transaction'), findsNothing);
      // Broadcast already: in the mempool until the wallet loads it.
      expect(find.text('Pending in the mempool'), findsOneWidget);
      expect(find.text('Secure Bitcoin'), findsOneWidget);
      // No note until the transaction exists, nor its placeholder.
      expect(find.text('Add note'), findsNothing);
      expect(find.byType(BullShimmerLine), findsNothing);
    });

    testWidgets('cannot be left while the phone signs, only until it sends', (
      tester,
    ) async {
      final pending = PendingBroadcast(walletId: 'w1', isLiquid: false);
      await pump(
        tester,
        query: '?walletId=w1&returnHome=true',
        extra: pending,
        detailsState: const TransactionDetailsState(),
      );

      // Leaving now would close the send before anything went out: no Close
      // is offered, and system back does nothing.
      expect(find.byTooltip('Close'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_MockActions.homes, 0);
      expect(find.byType(BullPaymentTransition), findsOneWidget);

      // The request went out: it reaches the network even if left, however
      // long the broadcast takes.
      pending.sending();
      await tester.pump();
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(_MockActions.homes, 1);
    });

    testWidgets('a failed send closes them, back to the sender', (
      tester,
    ) async {
      final pending = PendingBroadcast(walletId: 'w1', isLiquid: false);
      await pump(
        tester,
        query: '?walletId=w1&returnHome=true',
        extra: pending,
        detailsState: const TransactionDetailsState(),
        routeBelow: true,
      );
      await tester.tap(find.text('below'));
      // The scene loops: let the push land rather than wait for it to settle.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(BullPaymentTransition), findsOneWidget);

      pending.fail();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(find.text('below'), findsOneWidget);
      expect(_MockActions.homes, 0);
    });

    test('a broadcast transaction can no longer fail', () {
      final pending = PendingBroadcast(walletId: 'w1', isLiquid: false)
        ..broadcast('tx')
        ..fail();
      expect(pending.stage.value, PendingBroadcastStage.sending);
      expect(pending.txId.value, 'tx');
    });

    testWidgets('its details offer Retry when the wallet wait expires', (
      tester,
    ) async {
      final pending = PendingBroadcast(walletId: 'w1', isLiquid: false)
        ..broadcast('tx');
      await pump(
        tester,
        query: '?walletId=w1&returnHome=true&view=details',
        extra: pending,
        detailsState: const TransactionDetailsState(
          failure: TransactionNotFoundFailure(),
        ),
      );
      await tester.pump(const Duration(seconds: 20));
      await tester.pump(const Duration(seconds: 20));
      await tester.pump(const Duration(minutes: 2));
      expect(polls, ['w1', 'w1', 'w1']);

      expect(
        find.text(
          'The transaction has been broadcast but is not yet available. '
          'Try again.',
        ),
        findsOneWidget,
      );
      await tester.tap(button('Retry'));
      await tester.pump();
      expect(polls, hasLength(4));
    });

    testWidgets('picks up a broadcast that returned before it opened', (
      tester,
    ) async {
      final pending = PendingBroadcast(walletId: 'w1', isLiquid: true)
        ..broadcast('tx');
      await pump(
        tester,
        query: '?walletId=w1&returnHome=true',
        extra: pending,
        detailsState: const TransactionDetailsState(),
      );
      await tester.pump();

      expect(details.loaded, [('tx', 'w1')]);
    });
  });

  testWidgets('a proven broadcast waits and syncs its wallet', (tester) async {
    await pump(
      tester,
      query: '?walletId=w1',
      extra: (txId: 'tx', walletId: 'w1', isLiquid: false),
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
    );
    expect(polls, ['w1']);
    expect(find.text('PAYMENT SENT'), findsOneWidget);
    expect(find.text('Could not load transaction'), findsNothing);
  });

  testWidgets('a missing ordinary transaction remains an error', (
    tester,
  ) async {
    await pump(
      tester,
      query: '?walletId=w1',
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
    );
    expect(polls, isEmpty);
    expect(find.text('Waiting for the transaction'), findsNothing);
  });

  testWidgets('broadcast context cannot apply to a different wallet', (
    tester,
  ) async {
    await pump(
      tester,
      query: '?walletId=w1',
      extra: (txId: 'tx', walletId: 'other', isLiquid: false),
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
    );
    expect(polls, isEmpty);
    expect(find.text('Waiting for the transaction'), findsNothing);
  });

  testWidgets('broadcast lookup is bounded and Retry starts a new attempt', (
    tester,
  ) async {
    await pump(
      tester,
      query: '?walletId=w1',
      extra: (txId: 'tx', walletId: 'w1', isLiquid: true),
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
    );
    await tester.pump(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 20));
    await tester.pump(const Duration(minutes: 2));
    expect(polls, ['w1', 'w1', 'w1']);
    final retry = find.widgetWithText(BullButton, 'RETRY');
    final details = find.widgetWithText(BullButton, 'DETAILS');
    final stack = tester.widget<BullActionStack>(find.byType(BullActionStack));
    expect(stack.primary.label, 'Details');
    expect(stack.secondary, isEmpty);
    expect(tester.widget<BullButton>(details).outlined, isFalse);
    expect(retry, findsNothing);
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(tester.widget<BullButton>(retry).outlined, isFalse);
    await tester.tap(retry);
    await tester.pump();
    expect(polls, hasLength(4));
  });

  testWidgets('Details offers Retry when the indexing wait expires', (
    tester,
  ) async {
    await pump(
      tester,
      query: '?walletId=w1',
      extra: (txId: 'tx', walletId: 'w1', isLiquid: true),
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
    );
    await tester.tap(button('Details'));
    await tester.pump();
    expect(find.byType(BullDetailsSkeleton), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 20));
    expect(button('Retry'), findsOneWidget);
    await tester.tap(button('Retry'));
    await tester.pump();
    expect(polls, hasLength(4));
  });

  testWidgets('broadcast lookup pauses while the app is not resumed', (
    tester,
  ) async {
    await pump(
      tester,
      query: '?walletId=w1',
      extra: (txId: 'tx', walletId: 'w1', isLiquid: true),
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
    );
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    await tester.pump(const Duration(minutes: 2));
    expect(polls, hasLength(1));
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(polls, hasLength(2));
  });

  testWidgets('broadcast lookup pauses while another route is visible', (
    tester,
  ) async {
    await pump(
      tester,
      query: '?walletId=w1',
      extra: (txId: 'tx', walletId: 'w1', isLiquid: true),
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
    );
    final router = GoRouter.of(
      tester.element(find.byType(TransactionDetailsView)),
    );
    unawaited(router.push('/other'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 2));
    expect(polls, hasLength(1));
    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(polls, hasLength(2));
  });

  testWidgets('a stalled sync is bounded and loses its admission', (
    tester,
  ) async {
    final gate = Completer<void>();
    late bool Function() active;
    await pump(
      tester,
      query: '?walletId=w1',
      extra: (txId: 'tx', walletId: 'w1', isLiquid: true),
      detailsState: const TransactionDetailsState(
        failure: TransactionNotFoundFailure(),
      ),
      pollOverride: (_, {required isActive}) {
        active = isActive;
        return gate.future;
      },
    );
    expect(active(), isTrue);
    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(active(), isFalse);
    expect(details.refreshes, 1);
    gate.complete();
  });

  for (final animations in [true, false]) {
    testWidgets('observation opens the configured view: $animations', (
      tester,
    ) async {
      await pump(
        tester,
        query: '?walletId=w1',
        extra: (txId: 'tx', walletId: 'w1', isLiquid: false),
        animationsEnabled: animations,
        detailsState: const TransactionDetailsState(
          failure: TransactionNotFoundFailure(),
        ),
      );
      details.emit(TransactionDetailsState(transaction: pendingSend()));
      await tester.pump();
      await tester.pump();
      expect(
        status.observed,
        contains(
          const TransactionSettlementTarget(walletId: 'wallet', txId: 'tx'),
        ),
      );
      expect(
        find.byType(BullPaymentTransition),
        animations ? findsOneWidget : findsNothing,
      );
      expect(detailsBody, animations ? findsNothing : findsOneWidget);
    });
  }

  group('initial view', () {
    for (final transactionFirst in [true, false]) {
      testWidgets(
        'Status waits without painting Details (transaction first=$transactionFirst)',
        (tester) async {
          await pump(
            tester,
            animationsEnabled: null,
            detailsState: const TransactionDetailsState(),
          );
          expect(find.byType(TransactionDetailsView), findsOneWidget);
          final detailsPage = detailsBody;
          final scene = find.byType(BullPaymentTransition);
          expect(detailsPage, findsNothing);
          expect(scene, findsNothing);

          void transactionArrives() =>
              details.emit(TransactionDetailsState(transaction: pendingSend()));
          void preferenceArrives() => status.emit(
            const TransactionStatusState(animationsEnabled: true),
          );
          if (transactionFirst) {
            transactionArrives();
          } else {
            preferenceArrives();
          }
          await tester.pump();
          await tester.pump();
          expect(detailsPage, findsNothing);
          expect(scene, findsNothing);
          if (transactionFirst) {
            preferenceArrives();
          } else {
            transactionArrives();
          }
          await tester.pump();
          await tester.pump();
          expect(scene, findsOneWidget);
          expect(detailsPage, findsNothing);
          expect(button('Details'), findsOneWidget);
        },
      );
    }

    testWidgets(
      'history tap routes to the wallet transaction and opens Details',
      (tester) async {
        await pump(tester, fromHistory: true);
        await tester.tap(find.byType(TransactionHistoryEntry));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final screen = find.byType(TransactionDetailsView);
        expect(screen, findsOneWidget);
        final destination = GoRouterState.of(tester.element(screen));
        expect(destination.pathParameters, {'txId': 'tx'});
        expect(destination.uri.queryParameters['walletId'], 'wallet');
        expect(destination.uri.queryParameters['view'], 'details');
        expect(destination.uri.queryParameters['fromHistory'], 'true');
        expect(detailsBody, findsOneWidget);
        expect(find.byType(BullPaymentTransition), findsNothing);
        expect(find.byTooltip('Close'), findsOneWidget);
        // The payment status stays one tap away.
        await tester.tap(button('Status'));
        await tester.pump();
        expect(find.byType(BullPaymentTransition), findsOneWidget);
      },
    );

    testWidgets('opens on the payment status by default', (tester) async {
      await pump(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(detailsBody, findsNothing);
    });

    testWidgets('view=details opens on the details', (tester) async {
      await pump(tester, query: '?view=details');
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(detailsBody, findsOneWidget);
      expect(button('Details'), findsNothing);
      await tester.tap(button('Status'));
      await tester.pump();
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(button('Status'), findsNothing);
    });

    testWidgets('view=status opens on the payment status', (tester) async {
      await pump(tester, query: '?view=status');
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(detailsBody, findsNothing);
    });

    testWidgets('reduced motion shows the details alone with no bar', (
      tester,
    ) async {
      await pump(tester, reducedMotion: true);
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(detailsBody, findsOneWidget);
      expect(button('Status'), findsNothing);
    });

    testWidgets('a finished payment still offers both views', (tester) async {
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('tx', confirmed: true),
        ),
        statusState: TransactionStatusState(
          animationsEnabled: true,
          settlement: walletTx('tx', confirmed: true),
        ),
      );
      // The animation plays its final state, and Details is still available.
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(button('Status'), findsNothing);
      expect(button('Details'), findsOneWidget);

      await tester.tap(button('Details'));
      await tester.pump();
      expect(detailsBody, findsOneWidget);
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(button('Details'), findsNothing);

      await tester.tap(button('Status'));
      await tester.pump();
      expect(find.byType(BullPaymentTransition), findsOneWidget);
    });

    testWidgets('animations off opens on the details', (tester) async {
      await pump(tester, animationsEnabled: false);
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(detailsBody, findsOneWidget);
    });

    testWidgets('a pending refund opens on the status, with its button', (
      tester,
    ) async {
      await pump(tester, transaction: refundableSwap());
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(detailsBody, findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is BullButton &&
              widget.label.toLowerCase() == 'retry refund',
        ),
        findsOneWidget,
      );
    });

    for (final animated in [true, false]) {
      testWidgets(
        'a known order waits for the preference without a loader: $animated',
        (tester) async {
          final order = sellOrder();
          // The route seeds the details with the order it carries.
          await pump(
            tester,
            path: '/transaction/order/${order.orderId}',
            extra: order,
            animationsEnabled: null,
            detailsState: TransactionDetailsState(
              transaction: Transaction(order: order),
            ),
          );
          final scene = find.byType(BullPaymentTransition);
          final detailsPage = detailsBody;
          // Neither view shows before the preference: no flash of the scene
          // with animations off, and no loader for a frame or two.
          expect(find.byType(BullFadingLinearProgress), findsNothing);
          expect(scene, findsNothing);
          expect(detailsPage, findsNothing);

          status.emit(TransactionStatusState(animationsEnabled: animated));
          await tester.pump();
          await tester.pump();
          expect(scene, animated ? findsOneWidget : findsNothing);
          expect(detailsPage, animated ? findsNothing : findsOneWidget);
        },
      );
    }

    testWidgets('a payin held by a payjoin session says so and can be left', (
      tester,
    ) async {
      final order = sellOrder(payin: OrderPayinStatus.notStarted);
      final pending = PendingOrder(order);
      await pump(
        tester,
        routeBelow: true,
        detailsState: TransactionDetailsState(
          transaction: Transaction(order: order),
        ),
      );
      unawaited(
        TransactionsNavigation.openPendingOrder(
          tester.element(find.text('below')),
          pending,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final transition = find.byType(BullPaymentTransition);
      String status() =>
          tester.widget<BullPaymentTransition>(transition).status;
      String? firstStep() => tester
          .widget<BullPaymentTransition>(transition)
          .progress
          ?.steps
          .first;
      expect(status(), 'Sending your bitcoin…');
      expect(find.byTooltip('Close'), findsNothing);

      // Signed and handed to the session: it goes out whatever happens here.
      pending.confirmed(order, payjoinRequested: true);
      await tester.pump();
      expect(firstStep(), 'Payjoin setup');
      expect(find.byTooltip('Close'), findsOneWidget);

      pending.confirmed(order, payinTxId: 'payin');
      await tester.pump();
      expect(status(), 'You sold bitcoin');
    });

    testWidgets('a Lightning voucher is claimed from the status and details', (
      tester,
    ) async {
      for (final query in ['', '?view=details']) {
        await pump(
          tester,
          query: query,
          detailsState: TransactionDetailsState(
            transaction: Transaction(
              order: buyOrder(
                payout: OrderPayoutStatus.awaitingClaim,
                method: OrderPaymentMethod.lnUrl,
              ).copyWith(lnUrl: 'LNURL1'),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        if (query.isEmpty) {
          expect(tester.widget<BullButton>(button('Claim')).outlined, isFalse);
          expect(tester.widget<BullButton>(button('Details')).outlined, isTrue);
        }
        await tester.tap(button('Claim'));
        await tester.pump();
        expect(_MockActions.claims, 1);
        expect(details.refreshes, 1);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    group('an expired order', () {
      final expired = (sellOrder(
        payin: OrderPayinStatus.awaitingPayment,
      ) as SellOrder).copyWith(orderStatus: OrderStatus.expired);
      Finder button(String label) => find.byWidgetPredicate(
        (widget) => widget is BullButton && widget.label == label,
      );
      Future<void> show(
        WidgetTester tester, {
        TransactionFailure? failure,
        String query = '',
        Object? extra,
      }) => pump(
        tester,
        path: '/transaction/tx',
        query: query,
        extra: extra,
        detailsState: TransactionDetailsState(
          transaction: Transaction(order: expired),
          failure: failure,
        ),
      );

      testWidgets('offers a new price on its status', (tester) async {
        await show(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(button('Cancel order'), findsNothing);
        expect(button('Ask about this order'), findsNothing);
        // The new price is the main action: filled, above an outlined Details.
        final refresh = button('Refresh exchange rate');
        expect(tester.widget<BullButton>(refresh).outlined, isFalse);
        expect(tester.widget<BullButton>(button('Details')).outlined, isTrue);
        expect(
          tester.getTopLeft(refresh).dy,
          lessThan(tester.getTopLeft(button('Details')).dy),
        );
        await tester.tap(button('Refresh exchange rate'));
        await tester.pump();
        expect(details.orderRefreshes, 1);
        // Back from the confirm page the order is read again.
        expect(details.refreshes, 1);
      });

      testWidgets('a failed refresh shows once, where it was tapped', (
        tester,
      ) async {
        await show(tester);
        details.orderActionAnswer = const Err(TransactionOrderActionFailure());
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(button('Refresh exchange rate'));
        await tester.pump();
        expect(details.orderRefreshes, 1);
        expect(find.text('Oops! Something went wrong'), findsOneWidget);
        // Nothing opened, so nothing is read again.
        expect(details.refreshes, 0);
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.text('Oops! Something went wrong'), findsNothing);
        expect(button('Refresh exchange rate'), findsOneWidget);
      });

      testWidgets('with no new price can only be cancelled', (tester) async {
        await show(
          tester,
          failure: const TransactionOrderNotRefreshableFailure(),
        );
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(
          find.textContaining('can no longer be refreshed'),
          findsOneWidget,
        );
        expect(button('Refresh exchange rate'), findsNothing);
        expect(button('Cancel order'), findsOneWidget);
      });

      testWidgets('is cancelled from its details, once confirmed', (
        tester,
      ) async {
        await show(tester, query: '?view=details');
        await tester.pump(const Duration(seconds: 1));
        expect(button('Refresh exchange rate'), findsNothing);
        for (final (answer, cancels) in [
          ('Keep order', 0),
          ('Cancel order', 1),
        ]) {
          await tester.tap(button('Cancel order'));
          await tester.pumpAndSettle();
          expect(find.text('Cancel your order?'), findsOneWidget);
          await tester.tap(button(answer).last);
          await tester.pumpAndSettle();
          expect(details.orderCancels, cancels);
        }
      });
    });

    testWidgets('a pending order follows its flow, then closes on failure', (
      tester,
    ) async {
      final order = sellOrder(payin: OrderPayinStatus.notStarted);
      final pending = PendingOrder(order);
      await pump(
        tester,
        routeBelow: true,
        detailsState: TransactionDetailsState(
          transaction: Transaction(order: order),
        ),
      );
      unawaited(
        TransactionsNavigation.openPendingOrder(
          tester.element(find.text('below')),
          pending,
        ),
      );
      // The scene loops: let the push land rather than wait for it to settle.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final transition = find.byType(BullPaymentTransition);
      expect(transition, findsOneWidget);
      expect(find.byType(BullFadingLinearProgress), findsNothing);
      BullPaymentProgress? progress() =>
          tester.widget<BullPaymentTransition>(transition).progress;
      expect(progress()?.completed, 0);
      expect(details.loadedOrders, isEmpty);

      // Leaving now would drop the flow still paying the order in: no Close
      // is offered, and system back does nothing.
      expect(find.byTooltip('Close'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_MockActions.exchanges, 0);
      expect(transition, findsOneWidget);

      // The payin went out before the exchange reports it.
      pending.confirmed(order, payinTxId: 'payin');
      await tester.pump();
      expect(progress()?.completed, 2);
      expect(details.loadedOrders, [order.orderId]);

      final received = sellOrder(payin: OrderPayinStatus.completed);
      pending.confirmed(received);
      await tester.pump();
      expect(details.state.transaction?.order, received);
      expect(progress()?.completed, 3);

      // Once sent, Close returns to the exchange, not the flow below.
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      expect(_MockActions.exchanges, 1);

      pending.fail();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(transition, findsNothing);
      expect(find.text('below'), findsOneWidget);
    });

    testWidgets('waits for the preference before choosing', (tester) async {
      await pump(tester, animationsEnabled: null);
      expect(find.byType(BullPaymentTransition), findsNothing);
      status.emit(const TransactionStatusState(animationsEnabled: true));
      await tester.pump();
      await tester.pump();
      expect(find.byType(BullPaymentTransition), findsOneWidget);
    });

    for (final completed in [false, true]) {
      testWidgets(
        'a funding order without animation shows details alone (completed=$completed)',
        (tester) async {
          await pump(
            tester,
            transaction: Transaction(
              order: Order.funding(
                orderId: 'funding',
                orderType: OrderType.funding,
                message: OrderMessage(code: '', message: ''),
                orderNumber: 4,
                payinAmount: 100,
                payinCurrency: 'CAD',
                payoutAmount: 100,
                payoutCurrency: 'CAD',
                payinMethod: OrderPaymentMethod.eTransfer,
                payoutMethod: OrderPaymentMethod.cadBalance,
                orderStatus: completed
                    ? OrderStatus.completed
                    : OrderStatus.inProgress,
                payinStatus: OrderPayinStatus.completed,
                payoutStatus: completed
                    ? OrderPayoutStatus.completed
                    : OrderPayoutStatus.inProgress,
                createdAt: DateTime.utc(2026),
                environment: ExchangeEnvironment.testnet,
              ),
            ),
          );
          expect(detailsBody, findsOneWidget);
          expect(button('Status'), findsNothing);
          expect(find.byType(BullPaymentTransition), findsNothing);
        },
      );
    }
  });

  group('system back', () {
    testWidgets('closes exactly once on the status view', (tester) async {
      await pump(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_MockActions.homes, 1);
    });

    testWidgets('closes exactly once on the details view of a built status', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(button('Details'));
      await tester.pump();
      expect(detailsBody, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_MockActions.homes, 1);
    });

    testWidgets('closes exactly once on a details-only screen', (tester) async {
      await pump(tester, query: '?returnHome=true&view=details');
      expect(find.byType(BullPaymentTransition), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_MockActions.homes, 1);
    });

    testWidgets('returnHome wins over a route below', (tester) async {
      await pump(tester, routeBelow: true);
      await tester.tap(find.text('below'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_MockActions.homes, 1);
      expect(find.text('home'), findsOneWidget);
      expect(find.text('below'), findsNothing);
    });
  });

  group('switching', () {
    testWidgets('the buttons switch between status and details', (
      tester,
    ) async {
      await pump(tester);
      expect(button('Status'), findsNothing);
      expect(button('Details'), findsOneWidget);
      expect(_barTitle('Transaction details'), findsNothing);

      await tester.tap(button('Details'));
      await tester.pump();
      expect(detailsBody, findsOneWidget);
      expect(find.byType(BullPaymentTransition), findsNothing);
      expect(button('Status'), findsOneWidget);

      await tester.tap(button('Status'));
      await tester.pump();
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(detailsBody, findsNothing);
    });

    testWidgets('the route actions share the pinned bottom edge', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      final onStatus = tester.getRect(button('Details'));

      await tester.tap(button('Details'));
      await tester.pump();
      expect(detailsBody, findsOneWidget);
      final onDetails = tester.getRect(button('Status'));
      expect(onDetails.bottom, onStatus.bottom);

      await tester.tap(button('Status'));
      await tester.pump();
      expect(tester.getRect(button('Details')), onStatus);
      // Centred on the screen.
      expect(onStatus.center.dx, 400);
    });

    testWidgets('animations off or unknown shows no switch', (tester) async {
      await pump(tester, animationsEnabled: false);
      expect(detailsBody, findsOneWidget);
      expect(button('Status'), findsNothing);
      expect(button('Details'), findsNothing);

      await pump(tester, animationsEnabled: null);
      expect(button('Status'), findsNothing);
      expect(button('Details'), findsNothing);
    });

    testWidgets('the switch is reachable and activated from the keyboard', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      var guard = 0;
      bool onDetails() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<BullButton>()
              ?.label ==
          'Details';
      while (!onDetails() && guard++ < 20) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(guard, lessThan(20));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(detailsBody, findsOneWidget);
      expect(find.byType(BullPaymentTransition), findsNothing);
    });

    testWidgets('Status is secondary to Add note; Details stands alone', (
      tester,
    ) async {
      await pump(tester);
      expect(button('Status'), findsNothing);
      expect(tester.widget<BullButton>(button('Details')).outlined, isFalse);

      await tester.tap(button('Details'));
      await tester.pump();
      expect(button('Details'), findsNothing);
      expect(tester.widget<BullButton>(button('Status')).outlined, isTrue);
      expect(tester.widget<BullButton>(button('Add note')).outlined, isFalse);
    });

    testWidgets('the buttons are semantic buttons', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await pump(tester);
        final detailsAction = find.bySemanticsLabel('Details');
        expect(detailsAction, findsOneWidget);
        expect(
          tester.getSemantics(detailsAction),
          matchesSemantics(
            label: 'Details',
            isButton: true,
            isEnabled: true,
            hasEnabledState: true,
            hasTapAction: true,
            isFocusable: true,
            hasFocusAction: true,
          ),
        );
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('the hidden status view does not tick', (tester) async {
      await pump(tester, query: '?view=details');
      await tester.tap(button('Status'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.transientCallbackCount, greaterThan(0));

      await tester.tap(button('Details'));
      await tester.pump();
      // Past the button's own ink splash, nothing is left ticking.
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a status view never shown is never built', (tester) async {
      await pump(tester, animationsEnabled: false);
      expect(
        find.byType(BullPaymentTransition, skipOffstage: false),
        findsNothing,
      );
    });
  });

  group('details view', () {
    testWidgets('Add note opens the labels sheet and adds the typed label', (
      tester,
    ) async {
      await pump(tester, query: '?view=details');
      await tester.tap(button('Add note'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BullLabelsSheet);
      expect(sheet, findsOneWidget);
      final input = find.descendant(
        of: sheet,
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(input).controller.text, isEmpty);
      await tester.enterText(input, '  December savings  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(details.savedNotes, ['December savings']);
      expect(tester.widget<EditableText>(input).controller.text, isEmpty);
      expect(
        find.descendant(of: sheet, matching: find.text('December savings')),
        findsOneWidget,
      );
      await tester.tap(button('Done'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
    });

    testWidgets('deletes the selected note by id and not a system label', (
      tester,
    ) async {
      await pump(
        tester,
        query: '?view=details',
        transaction: Transaction(
          walletTransaction: walletTx('tx').copyWith(
            labels: [
              Label.tx(id: 11, transactionId: 'tx', label: 'Same text'),
              Label.tx(id: 12, transactionId: 'tx', label: 'Same text'),
              Label.tx(
                id: 13,
                transactionId: 'tx',
                label: LabelSystem.swaps.label,
              ),
            ],
          ),
        ),
      );
      expect(find.byType(BullNoteRow), findsNWidgets(2));
      // Named as the user reads it, as a tag: not its stored code.
      expect(find.widgetWithText(BullLabelChip, 'Swaps'), findsOneWidget);
      expect(find.text(LabelSystem.swaps.label), findsNothing);
      final secondNote = find.byKey(const ValueKey(12));
      await tester.ensureVisible(secondNote);
      await tester.tap(
        find.descendant(of: secondNote, matching: find.byTooltip('Delete')),
      );
      await tester.pump();
      expect(details.deletedNotes, [12]);
    });

    testWidgets('pull to refresh stays on the details', (tester) async {
      await pump(tester, query: '?view=details');
      await tester.drag(find.byType(ListView), const Offset(0, 420));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(details.refreshes, 1);
    });

    for (final theme in [AppThemeType.light, AppThemeType.dark]) {
      testWidgets('details use one readable refresh line in $theme', (
        tester,
      ) async {
        await pump(
          tester,
          query: '?view=details',
          theme: theme,
          detailsState: TransactionDetailsState(
            transaction: pendingSend(),
            retryingSwap: true,
          ),
        );
        final gate = Completer<void>();
        details.refreshGate = gate;
        final appBar = find.byType(AppBar);
        final operationBar = find.descendant(
          of: appBar,
          matching: find.byType(LinearProgressIndicator),
        );
        expect(operationBar, findsOneWidget);

        await tester.drag(find.byType(ListView), const Offset(0, 420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        final line = find.byKey(const ValueKey('bull-refresh-progress'));
        final bar = find.descendant(
          of: line,
          matching: find.byType(LinearProgressIndicator),
        );
        final fade = find.descendant(
          of: line,
          matching: find.byType(FadeTransition),
        );
        final context = tester.element(bar);
        expect(details.refreshes, 1);
        expect(
          ProgressIndicatorTheme.of(context).color,
          context.bull.primaryText,
        );
        expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
        expect(tester.getTopLeft(line).dy, tester.getBottomLeft(appBar).dy);
        expect(operationBar, findsNothing);

        gate.complete();
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester.widget<FadeTransition>(fade).opacity.value,
          inExclusiveRange(0, 1),
        );
        expect(operationBar, findsNothing);
        await tester.pump(const Duration(milliseconds: 550));
        await tester.pump();
        expect(operationBar, findsOneWidget);
        details.emit(details.state.copyWith(retryingSwap: false));
        await tester.pumpAndSettle();
      });
    }

    testWidgets('Status remains pinned below the details content', (
      tester,
    ) async {
      await pump(tester, query: '?view=details');
      final footer = tester.getRect(button('Status'));
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pump();
      expect(button('Status'), findsOneWidget);
      expect(button('Details'), findsNothing);
      expect(tester.getRect(button('Status')), footer);
    });
  });

  group('close', () {
    testWidgets('close on the status view keeps the returnHome semantics', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('system back on the status view goes home', (tester) async {
      await pump(tester);
      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(handled, isTrue);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('close on the details view keeps the returnHome semantics', (
      tester,
    ) async {
      await pump(tester, query: '?view=details&returnHome=true');
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is BullGlyph && widget.shape == BullGlyphShape.back,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });
  });

  for (final size in [const Size(336, 696), const Size(512, 800)]) {
    for (final theme in [AppThemeType.light, AppThemeType.dark]) {
      for (final inset in [false, true]) {
        testWidgets(
          'Status chrome matches Details at $size $theme safe=$inset',
          (tester) async {
            final safe = inset
                ? const EdgeInsets.only(top: 28, bottom: 16)
                : EdgeInsets.zero;
            final incoming = (size.width == 336) != inset;
            await pump(
              tester,
              size: size,
              theme: theme,
              safeInsets: safe,
              transaction: Transaction(
                walletTransaction: walletTx(
                  'tx',
                  confirmed: true,
                  incoming: incoming,
                ),
              ),
            );
            final bar = find.byType(BullTopBar);
            final close = find.byTooltip('Close');
            expect(bar, findsOneWidget);
            expect(close, findsOneWidget);
            expect(find.byType(BackButton), findsNothing);
            final statusTitle = find.descendant(
              of: bar,
              matching: _barTitle(incoming ? 'Receive' : 'Send'),
            );
            expect(statusTitle, findsOneWidget);
            final darkForeground = AppTheme.themeData(AppThemeType.dark)
                .extension<BullTheme>()
                ?.text;
            expect(darkForeground, isNotNull);
            expect(
              tester.widget<Text>(statusTitle).style?.color,
              darkForeground,
            );
            expect(
              tester
                  .widget<IconButton>(
                    find.descendant(of: bar, matching: find.byType(IconButton)),
                  )
                  .color,
              darkForeground,
            );
            final statusHeader = tester.getRect(bar);
            final statusTitleCenter = tester.getCenter(statusTitle);
            final statusClose = tester.getRect(close);
            expect(statusClose.width, greaterThanOrEqualTo(48));
            expect(statusClose.height, greaterThanOrEqualTo(48));
            final statusSwitcher = tester.getRect(button('Details'));
            final badge = tester.getRect(find.text('BITCOIN'));
            final scene = tester.getRect(find.byType(BullPaymentAnimation));
            expect(statusTitleCenter.dx, closeTo(size.width / 2, 1));
            expect(statusHeader.bottom, lessThanOrEqualTo(badge.top));
            expect(badge.bottom, lessThanOrEqualTo(scene.top));
            expect(statusTitleCenter.dy, greaterThan(safe.top));
            expect(
              statusSwitcher.bottom,
              lessThanOrEqualTo(size.height - safe.bottom),
            );
            expect(button('Status'), findsNothing);

            await tester.tap(button('Details'));
            await tester.pump();
            final detailsTitle = find.descendant(
              of: bar,
              matching: _barTitle(incoming ? 'Received' : 'Sent'),
            );
            final back = find.byTooltip('Back');
            expect(tester.getRect(back).size, statusClose.size);
            expect(tester.getRect(bar).bottom, closeTo(statusHeader.bottom, 3));
            expect(
              tester.getCenter(detailsTitle).dy,
              closeTo(statusTitleCenter.dy, 3),
            );
            expect(
              tester.getRect(button('Status')).bottom,
              statusSwitcher.bottom,
            );
            expect(button('Details'), findsNothing);

            await tester.tap(button('Status'));
            await tester.pump();
            expect(tester.getRect(close), statusClose);
            expect(tester.getRect(button('Details')), statusSwitcher);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  testWidgets('a busy Details chrome keeps the Status title line', (
    tester,
  ) async {
    await pump(
      tester,
      size: const Size(336, 696),
      safeInsets: const EdgeInsets.only(top: 28, bottom: 16),
      detailsState: TransactionDetailsState(
        transaction: Transaction(
          walletTransaction: walletTx('tx', confirmed: true),
        ),
        retryingSwap: true,
      ),
    );
    final bar = find.byType(BullTopBar);
    final statusHeader = tester.getRect(bar);
    final statusTitleCenter = tester.getCenter(
      find.descendant(of: bar, matching: _barTitle('Send')),
    );
    final statusClose = tester.getRect(find.byTooltip('Close'));

    await tester.tap(button('Details'));
    await tester.pump();
    final strip = find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(BullFadingLinearProgress),
    );
    expect(strip, findsOneWidget);
    final back = tester.getRect(find.byTooltip('Back'));
    expect(back.size, statusClose.size);
    expect(
      back.center.dy,
      closeTo(statusClose.center.dy, 0.5),
      reason: 'the busy strip must not push the bar controls down',
    );
    expect(
      tester
          .getCenter(find.descendant(of: bar, matching: _barTitle('Sent')))
          .dy,
      closeTo(statusTitleCenter.dy, 0.5),
      reason: 'the busy strip must not move the title off the Status line',
    );
    expect(
      tester.getRect(strip).top,
      greaterThanOrEqualTo(statusHeader.bottom),
      reason: 'the strip paints under the toolbar band, not inside it',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the initial Status loader keeps the resolved Close geometry', (
    tester,
  ) async {
    await pump(
      tester,
      animationsEnabled: null,
      size: const Size(336, 696),
      safeInsets: const EdgeInsets.only(top: 28, bottom: 16),
    );
    final bar = find.byType(BullTopBar);
    final appBar = find.byType(AppBar);
    final detailsPage = detailsBody;
    final scene = find.byType(BullPaymentTransition);

    Rect closeRect(String label) {
      final close = find.byTooltip(label);
      expect(close, findsOneWidget);
      final data = tester.getSemantics(close).getSemanticsData();
      expect([data.label, data.tooltip], contains(label));
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      return tester.getRect(close);
    }

    expect(find.byType(BullStatusSkeleton), findsOneWidget);
    expect(detailsPage, findsNothing);
    expect(scene, findsNothing);
    expect(_barTitle('Transaction status'), findsOneWidget);
    final loadingClose = closeRect('Close');

    status.emit(const TransactionStatusState(animationsEnabled: true));
    await tester.pump();
    expect(detailsPage, findsNothing);
    await tester.pump();
    expect(detailsPage, findsNothing);
    expect(scene, findsOneWidget);
    expect(button('Details'), findsOneWidget);
    final statusClose = closeRect('Close');
    final statusHeaderBottom = tester.getRect(bar).bottom;

    await tester.tap(button('Details'));
    await tester.pump();
    expect(detailsPage, findsOneWidget);
    final detailsClose = closeRect('Back');
    expect(statusClose.size, detailsClose.size);
    expect(tester.getRect(appBar).bottom, closeTo(statusHeaderBottom, 3));
    expect(loadingClose, statusClose);
    expect(loadingClose.width, greaterThanOrEqualTo(48));
    expect(loadingClose.height, greaterThanOrEqualTo(48));
  });

  testWidgets('Status header and close track the top safe inset exactly', (
    tester,
  ) async {
    final bar = find.byType(BullTopBar);
    final close = find.byTooltip('Close');
    Future<(double, double)> measure(double top) async {
      await pump(
        tester,
        size: const Size(336, 696),
        safeInsets: EdgeInsets.only(top: top, bottom: 16),
        transaction: Transaction(
          walletTransaction: walletTx('tx', confirmed: true),
        ),
      );
      expect(button('Details'), findsOneWidget);
      return (tester.getRect(bar).top, tester.getRect(close).top);
    }

    final (flatHeader, flatClose) = await measure(0);
    await tester.pumpWidget(const SizedBox.shrink());
    final (insetHeader, insetClose) = await measure(28);
    expect(insetHeader - flatHeader, closeTo(28, 0.01));
    expect(insetClose - flatClose, closeTo(28, 0.01));
  });

  group('payjoin outcome', () {
    const explanation =
        'Sent without Payjoin: the recipient did not complete the Payjoin, '
        'so a standard transaction was broadcast instead.';

    testWidgets('an aborted sender payjoin explains the fallback', (
      tester,
    ) async {
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('original'),
          payjoin: senderSession(PayjoinStatus.aborted),
        ),
        query: '?walletId=wallet&view=details',
      );
      expect(find.text('Aborted'), findsOneWidget);
      expect(find.text(explanation), findsOneWidget);
    });

    testWidgets('a completed sender payjoin carries no fallback text', (
      tester,
    ) async {
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('original'),
          payjoin: senderSession(PayjoinStatus.completed, txId: 'original'),
        ),
        query: '?walletId=wallet&view=details',
      );
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text(explanation), findsNothing);
    });

    testWidgets('an aborted receiver payjoin explains the payment landed', (
      tester,
    ) async {
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('original'),
          payjoin: receiverSession(PayjoinStatus.aborted, amountSat: 50000),
        ),
        query: '?walletId=wallet&view=details',
      );
      expect(find.text('Aborted'), findsOneWidget);
      expect(_barTitle('Received'), findsOneWidget);
      expect(
        find.text(
          'A Payjoin could not be completed this time, so the payment was '
          'received as a regular transaction.',
        ),
        findsOneWidget,
      );
      expect(find.text(explanation), findsNothing);
    });

    testWidgets('an abort does not infer its cause from the current minimum', (
      tester,
    ) async {
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('original'),
          payjoin: receiverSession(PayjoinStatus.aborted, amountSat: 5000),
        ),
        query: '?walletId=wallet&view=details',
      );
      expect(_barTitle('Received'), findsOneWidget);
      expect(find.text('Amount Below Payjoin Minimum'), findsNothing);
    });

    testWidgets('an expired receiver payjoin explains the closed window', (
      tester,
    ) async {
      await pump(
        tester,
        transaction: Transaction(
          // This wallet transaction is not the payjoin's original, so the
          // session's own status is the one on display.
          walletTransaction: walletTx('wallet-tx'),
          payjoin: receiverSession(
            PayjoinStatus.expired,
            expiresAt: DateTime.utc(2026, 1, 2),
          ),
        ),
        query: '?walletId=wallet&view=details',
      );
      expect(find.text('Expired'), findsOneWidget);
      expect(find.text('Payjoin timed out'), findsNothing);
      expect(
        find.text(
          'The payjoin window closed. The payment is being received as a '
          'regular transaction instead.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('an expired receiver payjoin with no payment says so', (
      tester,
    ) async {
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('wallet-tx'),
          payjoin: receiverSession(
            PayjoinStatus.expired,
            hasOriginal: false,
            expiresAt: DateTime.utc(2026, 1, 2),
          ),
        ),
        query: '?walletId=wallet&view=details',
      );
      expect(find.text('Payjoin timed out'), findsNothing);
      expect(
        find.text('The payjoin window closed and no payment arrived.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('is being received as a regular transaction'),
        findsNothing,
      );
    });

    testWidgets('a receiver payjoin under an imminent fallback counts down', (
      tester,
    ) async {
      final now = DateTime.now();
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('wallet-tx'),
          payjoin: receiverSession(
            PayjoinStatus.requested,
            expiresAt: now.add(const Duration(minutes: 30)),
          ),
        ),
        query: '?walletId=wallet&view=details',
      );
      expect(find.text('Switching to a regular payment in'), findsOneWidget);
    });

    testWidgets('a receiver payjoin far from its fallback has no countdown', (
      tester,
    ) async {
      final now = DateTime.now();
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('wallet-tx'),
          payjoin: receiverSession(
            PayjoinStatus.requested,
            expiresAt: now.add(const Duration(hours: 3)),
          ),
        ),
        query: '?walletId=wallet&view=details',
      );
      expect(find.text('Switching to a regular payment in'), findsNothing);
    });

    testWidgets('a completed receiver payjoin carries no outcome text', (
      tester,
    ) async {
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('pj'),
          payjoin: receiverSession(
            PayjoinStatus.completed,
            txId: 'pj',
            amountSat: 5000,
          ),
        ),
        query: '?walletId=wallet&view=details',
      );
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Amount Below Payjoin Minimum'), findsNothing);
      expect(find.text('Received Without Payjoin'), findsNothing);
      expect(find.text('Payjoin timed out'), findsNothing);
    });

    testWidgets('sending without Payjoin is pinned under both views', (
      tester,
    ) async {
      final now = DateTime.now();
      await pump(
        tester,
        transaction: Transaction(
          payjoin: senderSession(
            PayjoinStatus.requested,
            createdAt: now,
            expiresAt: now.add(const Duration(minutes: 30)),
          ),
        ),
        size: const Size(390, 844),
        query: '?walletId=wallet&view=status',
      );
      final initial = details.state;
      final pinned = find.descendant(
        of: find.byType(BullActionStack),
        matching: button('Send without Payjoin'),
      );
      expect(pinned, findsOneWidget);
      expect(button('Send without Payjoin'), findsOneWidget);
      final onStatus = tester.getRect(pinned);
      final viewDetails = tester.getRect(button('Details'));
      expect(onStatus.size, viewDetails.size);
      expect(onStatus.bottom, lessThan(viewDetails.top));
      final scene = find.byType(BullPaymentAnimation);
      final arranging = tester.getRect(scene);
      details.emit(
        TransactionDetailsState(
          transaction: Transaction(
            payjoin: senderSession(PayjoinStatus.completed, txId: 'pj'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(button('Send without Payjoin'), findsNothing);
      expect(tester.getRect(button('Details')), viewDetails);
      expect(tester.getRect(scene), arranging);
      details.emit(initial);
      await tester.pump();
      await tester.pump();

      await tester.tap(button('Details'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(pinned, findsOneWidget);
      expect(tester.widget<BullButton>(pinned).outlined, isTrue);
    });

    testWidgets('a paused sender can retry from both views', (tester) async {
      final now = DateTime.now();
      await pump(
        tester,
        transaction: Transaction(
          walletTransaction: walletTx('original'),
          payjoin: senderSession(
            PayjoinStatus.proposed,
            spendFailure: const PayjoinSpendBlockedFailure(),
            createdAt: now.subtract(const Duration(minutes: 1)),
            expiresAt: now.add(const Duration(minutes: 30)),
          ),
        ),
        query: '?walletId=wallet&view=details',
      );
      final page = detailsBody;
      expect(
        find.descendant(
          of: page,
          matching: find.textContaining('paused because the wallet'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: page,
          matching: find.text('Switching to a regular payment in'),
        ),
        findsOneWidget,
      );
      final retry = find.descendant(of: page, matching: button('Retry'));
      expect(retry, findsOneWidget);
      expect(tester.widget<BullButton>(retry).outlined, isTrue);

      await tester.tap(button('Status'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(button('Try again'));
      await tester.pump();
      expect(details.payjoinRetries, 1);
      expect(tester.widget<BullButton>(button('Details')).outlined, isFalse);
      expect(
        find.descendant(
          of: find.byType(BullActionStack),
          matching: button('Try again'),
        ),
        findsOneWidget,
      );
      await tester.tap(button('Details'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(retry);
      await tester.pump();
      expect(details.payjoinRetries, 2);
    });
  });

  group('settlement', () {
    const target = TransactionSettlementTarget(walletId: 'wallet', txId: 'tx');

    testWidgets('observes the settlement of the displayed transaction', (
      tester,
    ) async {
      await pump(tester);
      await tester.pump();
      expect(status.observed, [target]);
      details.emit(
        TransactionDetailsState(
          transaction: Transaction(walletTransaction: walletTx('other')),
        ),
      );
      await tester.pump();
      expect(
        status.observed.last,
        const TransactionSettlementTarget(walletId: 'wallet', txId: 'other'),
      );
    });

    testWidgets('polls the wallet while the status view waits', (tester) async {
      await pump(
        tester,
        statusState: const TransactionStatusState(
          animationsEnabled: true,
          settlementTarget: target,
        ),
      );
      expect(polls, ['wallet']);
    });

    testWidgets('polls a payjoin settlement from the status view', (
      tester,
    ) async {
      final now = DateTime(2026);
      await pump(
        tester,
        transaction: Transaction(
          payjoin: PayjoinReceiverSession(
            status: PayjoinStatus.completed,
            id: 'pj',
            network: BitcoinNetwork.mainnet,
            walletId: 'wallet',
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 1)),
            payjoinUri: 'https://example.com',
            transactionId: 'tx',
          ),
        ),
        statusState: const TransactionStatusState(
          animationsEnabled: true,
          settlementTarget: target,
        ),
      );
      expect(polls, ['wallet']);
    });

    testWidgets('does not poll once the settlement is confirmed', (
      tester,
    ) async {
      await pump(
        tester,
        statusState: TransactionStatusState(
          animationsEnabled: true,
          settlementTarget: target,
          settlement: walletTx('tx', confirmed: true),
        ),
      );
      expect(polls, isEmpty);
    });

    testWidgets('polls while the details are shown', (tester) async {
      await pump(
        tester,
        query: '?view=details',
        statusState: const TransactionStatusState(
          animationsEnabled: true,
          settlementTarget: target,
        ),
      );
      expect(polls, ['wallet']);
    });

    testWidgets('polls on a details-only screen', (tester) async {
      await pump(
        tester,
        reducedMotion: true,
        statusState: const TransactionStatusState(
          animationsEnabled: true,
          settlementTarget: target,
        ),
      );
      expect(button('Status'), findsNothing);
      expect(polls, ['wallet']);
    });
  });

  group('post-claim refresh', () {
    testWidgets(
      'the wallet poll starts once the order swap carries its payout',
      (tester) async {
        registerFallbackValue(
          const TransactionSettlementTarget(walletId: 'wallet', txId: 'tx'),
        );
        final observed = StreamController<WalletTransaction>.broadcast();
        addTearDown(observed.close);
        final watch = _MockWatchSettlement();
        when(() => watch.execute(any())).thenAnswer((_) => observed.stream);
        final live = TransactionStatusCubit(
          readAnimations: ReadTransactionPaymentAnimationsUsecase(
            _AnimationsOn(),
          ),
          watchSettlement: watch,
        );
        addTearDown(live.close);
        // The screen the Lightning flow hands off to: no receive bloc above it,
        // only the transaction its own watches resolve.
        await pump(
          tester,
          statusOverride: live,
          transaction: Transaction(
            orderSwap: orderSwap(
              input: OrderSwapNetwork.lightning,
              out: OrderSwapNetwork.bitcoin,
              destinationWalletId: 'wallet',
            ),
          ),
        );
        await live.loadPreference();
        await tester.pump();
        await tester.pump();

        // The exchange has not reported the payout yet: nothing settles it.
        expect(live.state.settlementTarget, isNull);
        expect(polls, isEmpty);

        // The app-level order swap watch reports the completed payout; the
        // details alone know the wallet to poll, no receive flow involved.
        details.emit(
          TransactionDetailsState(
            transaction: Transaction(
              orderSwap: orderSwap(
                status: OrderSwapLocalStatus.completed,
                input: OrderSwapNetwork.lightning,
                out: OrderSwapNetwork.bitcoin,
                destinationWalletId: 'wallet',
                payoutTxId: 'tx',
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(
          live.state.settlementTarget,
          const TransactionSettlementTarget(walletId: 'wallet', txId: 'tx'),
        );
        expect(polls, ['wallet']);
      },
    );
  });

  group('late settlement', () {
    testWidgets('the Status view keeps a sender Payjoin fallback visible '
        'when the original confirms', (tester) async {
      await tester.runAsync(() async {
        // The Ahem test font wraps the headline more than the app fonts at 360 dp.
        final fonts = Directory('assets/fonts').existsSync()
            ? 'assets/fonts'
            : '../../assets/fonts';
        for (final (family, asset) in [
          (BullTypography.fontFamily, 'GolosText.ttf'),
          (BullTypography.brandFamily, 'BebasNeue-Regular.ttf'),
        ]) {
          await (FontLoader(family)..addFont(
                File('$fonts/$asset').readAsBytes().then(ByteData.sublistView),
              ))
              .load();
        }
      });
      registerFallbackValue(
        const TransactionSettlementTarget(walletId: 'wallet', txId: 'original'),
      );
      final observed = StreamController<WalletTransaction>.broadcast();
      addTearDown(observed.close);
      final watch = _MockWatchSettlement();
      when(() => watch.execute(any())).thenAnswer((_) => observed.stream);
      final live = TransactionStatusCubit(
        readAnimations: ReadTransactionPaymentAnimationsUsecase(
          _AnimationsOn(),
        ),
        watchSettlement: watch,
      );
      addTearDown(live.close);
      await pump(
        tester,
        size: const Size(360, 800),
        query: '?walletId=wallet&view=status',
        statusOverride: live,
        transaction: Transaction(
          walletTransaction: walletTx('original'),
          payjoin: senderSession(PayjoinStatus.requested, txId: 'proposal'),
        ),
      );
      await live.loadPreference();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));

      final transition = find.byType(BullPaymentTransition);
      BullPaymentTransition animation() => tester.widget(transition);
      expect(find.text('PAYMENT SENT'), findsOneWidget);
      expect(
        find.textContaining('Payjoin failed, so this is a regular payment.'),
        findsOneWidget,
      );
      expect(animation().payjoin, isNull);
      expect(animation().progress?.skippedAt, 1);

      observed.add(walletTx('original', confirmed: true));
      await tester.pump();
      await tester.pump();
      expect(find.text('PAYMENT CONFIRMED'), findsOneWidget);
      expect(animation().progress?.skippedAt, 1);
    });

    testWidgets('a late confirmation settles the open view and stops polling', (
      tester,
    ) async {
      registerFallbackValue(
        const TransactionSettlementTarget(walletId: 'wallet', txId: 'tx'),
      );
      final observed = StreamController<WalletTransaction>.broadcast();
      addTearDown(observed.close);
      final watch = _MockWatchSettlement();
      when(() => watch.execute(any())).thenAnswer((_) => observed.stream);
      final live = TransactionStatusCubit(
        readAnimations: ReadTransactionPaymentAnimationsUsecase(
          _AnimationsOn(),
        ),
        watchSettlement: watch,
      );
      addTearDown(live.close);
      await pump(
        tester,
        statusOverride: live,
        transaction: Transaction(
          payjoin: receiverSession(PayjoinStatus.completed, txId: 'tx'),
        ),
      );
      await live.loadPreference();
      // The preference decides the opening view; the next frame builds it.
      await tester.pump();
      await tester.pump();

      final transition = find.byType(BullPaymentTransition);
      BullPaymentTransition animation() => tester.widget(transition);
      Future<void> observe(WalletTransaction transaction) async {
        observed.add(transaction);
        await tester.pump();
        await tester.pump();
      }

      // Received, waiting for the confirmation of the payjoin transaction.
      expect(find.byType(TransactionDetailsStatusSwitcher), findsOneWidget);
      expect(
        find.byType(TransactionDetailsViewPage, skipOffstage: false),
        findsOneWidget,
      );
      expect(animation().phase, BullPaymentPhase.sending);
      expect(animation().progress?.completed, 2);
      expect(polls, ['wallet']);

      // A confirmed transaction this screen is not showing settles nothing.
      await observe(walletTx('unrelated', confirmed: true));
      expect(animation().phase, BullPaymentPhase.sending);
      expect(animation().progress?.completed, 2);

      await observe(walletTx('tx', confirmed: true));
      expect(animation().phase, BullPaymentPhase.success);
      expect(animation().progress?.completed, 3);
      expect(animation().progress?.steps.last, 'Confirmed');

      // The settlement is known, so the wallet is no longer polled: the next
      // due pass never happens.
      final passes = polls.length;
      await tester.pump(
        SettlementSyncPoller.bitcoinDelay + const Duration(seconds: 1),
      );
      expect(polls.length, passes);
    });
  });
}
