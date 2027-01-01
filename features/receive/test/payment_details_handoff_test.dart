import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveAdvancedSettingsTile,
        ReceiveAmountField,
        ReceiveAmountPage,
        ReceiveLocalizations,
        ReceiveQrPage,
        ReceiveScaffoldPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, ScriptType;
import 'package:receive/receive.dart';
import 'package:receive/src/domain/usecases/poll_receive_wallet_usecase.dart';
import 'package:receive/src/widgets/receive_advanced_settings.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/receive_router.dart';
import 'package:receive/src/widgets/receive_request_amount.dart';
import 'package:swaps/swaps.dart'
    show LnReceiveSwap, Swap, SwapStatus, SwapType;
import 'package:transactions/routes.dart';
import 'package:transactions/setup.dart' show TransactionsLocalizations;
import 'package:transactions/transactions.dart'
    show WalletTransaction, WalletTransactionDirection, WalletTransactionStatus;

class _FakeBloc extends Fake implements ReceiveBloc {
  final _controller = StreamController<ReceiveState>.broadcast();
  ReceiveState _state;

  _FakeBloc([ReceiveState? initial]) : _state = initial ?? const ReceiveState();

  @override
  ReceiveState get state => _state;

  @override
  Stream<ReceiveState> get stream => _controller.stream;

  @override
  bool get isClosed => false;

  @override
  void add(ReceiveEvent event) {}

  @override
  void emit(ReceiveState next) {
    _state = next;
    _controller.add(next);
  }

  @override
  Future<void> close() => _controller.close();
}

ReceiveWallet _wallet() => ReceiveWallet(
  id: 'w1',
  network: BitcoinNetwork.mainnet,
  scriptType: ScriptType.bip84,
  signsLocally: true,
  signerDevice: null,
  balanceSat: BigInt.zero,
  confirmedBalanceSat: BigInt.zero,
);

WalletTransaction _tx(String id) => WalletTransaction(
  walletId: 'w1',
  network: BitcoinNetwork.mainnet,
  direction: WalletTransactionDirection.incoming,
  status: WalletTransactionStatus.pending,
  txId: id,
  amountSat: 1000,
  feeSat: 0,
  vsize: 1,
  inputs: const [],
  outputs: const [],
  isRbf: false,
);

void main() {
  late List<Uri> opened;
  setUp(() => opened = []);

  Future<_FakeBloc> pump(
    WidgetTester tester, {
    required bool reduced,
    required String location,
    required ReceiveType type,
    bool? animations = true,
  }) async {
    final bloc = _FakeBloc(
      ReceiveState(
        type: type,
        wallet: _wallet(),
        revealedAddressGeneration: 1,
        showPaymentAnimations: animations,
        // A failure keeps the receiving page static: its QR placeholder
        // shimmers otherwise, and an endless animation never settles.
        failure: const ReceiveAddressUnavailableFailure(),
      ),
    );
    addTearDown(() => unawaited(bloc.close()));
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: location,
      routes: [
        ReceiveRouter.mount(
          rootNavigatorKey: root,
          createBloc: (_) => bloc,
          poll: PollReceiveWalletUsecase((_, {required isActive}) async {}),
          openHome: (_) {},
          openPayjoinSettings: (_) {},
        ),
        GoRoute(
          name: TransactionsRoute.transactionDetails.name,
          path: TransactionsRoute.transactionDetails.path,
          builder: (_, state) {
            opened.add(state.uri);
            return const Text('transaction details');
          },
        ),
        GoRoute(
          name: TransactionsRoute.swapTransactionDetails.name,
          path: TransactionsRoute.swapTransactionDetails.path,
          builder: (_, state) {
            opened.add(state.uri);
            return const Text('swap details');
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: MaterialApp.router(
          theme: AppTheme.themeData(AppThemeType.dark),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ReceiveLocalizations.delegate,
            TransactionsLocalizations.delegate,
          ],
          supportedLocales: ReceiveLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    return bloc;
  }

  // The receive page can host an animated field: bounded pumps settle the
  // handoff without waiting on a cursor blink.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  ReceiveState onchain(ReceiveType type, {String txId = 'detected'}) =>
      ReceiveState(
        type: type,
        wallet: _wallet(),
        revealedAddressGeneration: 1,
        showPaymentAnimations: true,
        failure: const ReceiveAddressUnavailableFailure(),
        tx: _tx(txId),
      );

  testWidgets('Bitcoin Receive mounts the shared QR layout', (tester) async {
    await pump(
      tester,
      reduced: false,
      location: '/receive/bitcoin',
      type: ReceiveType.bitcoin,
    );
    expect(find.byType(ReceiveScaffoldPage), findsOneWidget);
    expect(find.byType(ReceiveQrPage), findsOneWidget);
    // The amount to request opens from a shared row under "More options"
    // (prototype `r-btc-more`), before the private label.
    expect(find.byType(BullMoreOptionsLink), findsOneWidget);
    final page = tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage));
    expect(page.amountInput, isNull);
    expect(
      (page.advancedSettings! as ReceiveAdvancedSettings).amount,
      isA<ReceiveRequestAmountField>(),
    );
  });

  testWidgets('Lightning entry mounts the same amount layout as its frame', (
    tester,
  ) async {
    await pump(
      tester,
      reduced: false,
      location: '/receive/lightning',
      type: ReceiveType.lightning,
    );
    expect(find.byType(ReceiveScaffoldPage), findsOneWidget);
    expect(find.byType(ReceiveAmountPage), findsOneWidget);
    expect(find.byType(ReceiveAmountField), findsOneWidget);
    expect(find.byType(ReceiveAdvancedSettingsTile), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is BullButton && w.label == 'Create invoice',
      ),
      findsOneWidget,
    );
    expect(find.byType(ReceiveQrPage), findsNothing);
  });

  ReceiveState lightning(SwapStatus status, {bool? animations = true}) =>
      ReceiveState(
        type: ReceiveType.lightning,
        wallet: _wallet(),
        revealedAddressGeneration: 1,
        showPaymentAnimations: animations,
        failure: const ReceiveAddressUnavailableFailure(),
        lightningSwap: Swap.lnReceive(
          id: 'swap',
          keyIndex: 0,
          type: SwapType.lightningToLiquid,
          status: status,
          network: BitcoinNetwork.testnet,
          creationTime: DateTime.utc(2026),
          receiveWalletId: 'w1',
          invoice: 'invoice',
        ) as LnReceiveSwap,
      );

  for (final type in [ReceiveType.bitcoin, ReceiveType.liquid]) {
    testWidgets('a detected ${type.name} payment opens the details on status', (
      tester,
    ) async {
      final bloc = await pump(
        tester,
        reduced: false,
        location: ReceiveRoute.receiveBitcoin.path,
        type: type,
      );
      bloc.emit(onchain(type));
      await settle(tester);
      expect(opened.single.path, '/transaction/detected');
      // Status is the default view: the details screen owns the bar.
      expect(opened.single.queryParameters.containsKey('view'), isFalse);
      expect(find.text('transaction details'), findsOneWidget);
      expect(find.text('View Details', skipOffstage: false), findsNothing);
      expect(find.byType(BullPaymentTransition), findsNothing);
    });
  }

  testWidgets('animations off opens the on-chain details without the bar', (
    tester,
  ) async {
    final bloc = await pump(
      tester,
      reduced: false,
      location: ReceiveRoute.receiveBitcoin.path,
      type: ReceiveType.bitcoin,
      animations: false,
    );
    bloc.emit(
      ReceiveState(
        type: ReceiveType.bitcoin,
        wallet: _wallet(),
        revealedAddressGeneration: 1,
        showPaymentAnimations: false,
        failure: const ReceiveAddressUnavailableFailure(),
        tx: _tx('detected'),
      ),
    );
    await settle(tester);
    expect(opened.single.path, '/transaction/detected');
    expect(opened.single.queryParameters['view'], 'details');
  });

  testWidgets('reduced motion opens the on-chain details without the bar', (
    tester,
  ) async {
    final bloc = await pump(
      tester,
      reduced: true,
      location: ReceiveRoute.receiveBitcoin.path,
      type: ReceiveType.bitcoin,
    );
    bloc.emit(onchain(ReceiveType.bitcoin));
    await settle(tester);
    expect(opened.single.path, '/transaction/detected');
    expect(opened.single.queryParameters['view'], 'details');
  });

  for (final status in [SwapStatus.paid, SwapStatus.completed]) {
    testWidgets('a $status lightning payment opens the swap details', (
      tester,
    ) async {
      final bloc = await pump(
        tester,
        reduced: false,
        location: ReceiveRoute.receiveLightning.path,
        type: ReceiveType.lightning,
      );
      bloc.emit(lightning(status));
      await settle(tester);
      expect(opened.single.path, '/transaction/swap/swap');
      expect(opened.single.queryParameters.containsKey('view'), isFalse);
      expect(find.text('swap details'), findsOneWidget);
      // The old payment-in-progress and payment-received detours are gone.
      expect(
        find.text('Payment in progress', skipOffstage: false),
        findsNothing,
      );
      expect(find.text('View Details', skipOffstage: false), findsNothing);
    });
  }

  testWidgets('animations off opens the lightning details without the bar', (
    tester,
  ) async {
    final bloc = await pump(
      tester,
      reduced: false,
      location: ReceiveRoute.receiveLightning.path,
      type: ReceiveType.lightning,
      animations: false,
    );
    bloc.emit(lightning(SwapStatus.paid, animations: false));
    await settle(tester);
    expect(opened.single.path, '/transaction/swap/swap');
    expect(opened.single.queryParameters['view'], 'details');
  });

  testWidgets('the lightning details open once', (tester) async {
    final bloc = await pump(
      tester,
      reduced: false,
      location: ReceiveRoute.receiveLightning.path,
      type: ReceiveType.lightning,
    );
    bloc.emit(lightning(SwapStatus.paid));
    // A second update can race the navigation: the shell must not open the
    // same payment twice.
    bloc.emit(lightning(SwapStatus.completed));
    await settle(tester);
    expect(opened.map((uri) => uri.path), ['/transaction/swap/swap']);
  });
}
