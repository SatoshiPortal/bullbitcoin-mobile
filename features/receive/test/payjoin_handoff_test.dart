import 'dart:async';

import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, ScriptType;
import 'package:receive/receive.dart';
import 'package:receive/setup.dart' show ReceiveLocalizations;
import 'package:receive/src/domain/usecases/poll_receive_wallet_usecase.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/ui/receive_router.dart';
import 'package:receive/src/ui/screens/receive_payjoin_fallback_screen.dart';
import 'package:transactions/routes.dart';
import 'package:transactions/setup.dart' show TransactionsLocalizations;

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

PayjoinReceiverSession _session(
  PayjoinStatus status, {
  bool hasOriginal = true,
  bool hasProposal = true,
  DateTime? now,
}) => PayjoinReceiverSession(
  status: status,
  id: 'session',
  network: BitcoinNetwork.mainnet,
  walletId: 'w1',
  createdAt: now ?? DateTime(2026),
  expiresAt: (now ?? DateTime(2026)).add(const Duration(hours: 24)),
  payjoinUri: 'https://example.com',
  transactionId: 'target',
  hasOriginalTransaction: hasOriginal,
  hasProposal: hasProposal,
);

void main() {
  late Uri? opened;
  setUp(() => opened = null);

  Future<_FakeBloc> pump(WidgetTester tester, {required bool reduced}) async {
    final bloc = _FakeBloc(
      ReceiveState(
        type: ReceiveType.bitcoin,
        wallet: _wallet(),
        revealedAddressGeneration: 1,
        showPaymentAnimations: null,
        failure: const ReceiveAddressUnavailableFailure(),
      ),
    );
    // A live stream listener could keep the controller's close future
    // pending; the fake's state is not needed after the test.
    addTearDown(() => unawaited(bloc.close()));
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: ReceiveRoute.receiveBitcoin.path,
      routes: [
        ReceiveRouter.mount(
          rootNavigatorKey: root,
          createBloc: (_) => bloc,
          poll: PollReceiveWalletUsecase((_, {required isActive}) async {}),
          openHome: (_) {},
          openPayjoinSettings: (_) {},
          successAnimation: const AssetImage('unused'),
        ),
        GoRoute(
          name: TransactionsRoute.payjoinTransactionDetails.name,
          path: TransactionsRoute.payjoinTransactionDetails.path,
          builder: (_, state) {
            opened = state.uri;
            return const Text('transaction details');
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

  ReceiveState payjoin(PayjoinStatus status, {bool? animations = true}) =>
      ReceiveState(
        type: ReceiveType.bitcoin,
        wallet: _wallet(),
        revealedAddressGeneration: 1,
        showPaymentAnimations: animations,
        // A failure keeps the receiving page static: its QR placeholder
        // shimmers otherwise, and an endless animation never settles.
        failure: const ReceiveAddressUnavailableFailure(),
        payjoin: _session(status),
      );

  for (final status in [
    PayjoinStatus.requested,
    PayjoinStatus.proposed,
    PayjoinStatus.completed,
  ]) {
    testWidgets('a $status payjoin hands off to the transaction details', (
      tester,
    ) async {
      final bloc = await pump(tester, reduced: false);
      bloc.emit(payjoin(status));
      await settle(tester);
      expect(opened?.path, '/transaction/payjoin/session');
      // Status is the default view: the details screen owns the bar.
      expect(opened?.queryParameters.containsKey('view'), isFalse);
      expect(find.text('transaction details'), findsOneWidget);
      expect(
        find.text('Payment in progress', skipOffstage: false),
        findsNothing,
      );
      expect(find.text('View Details', skipOffstage: false), findsNothing);
      expect(find.byType(ReceivePayjoinFallbackScreen), findsNothing);
    });
  }

  testWidgets('animations off opens the details view alone', (tester) async {
    final bloc = await pump(tester, reduced: false);
    bloc.emit(payjoin(PayjoinStatus.proposed, animations: false));
    await settle(tester);
    expect(opened?.path, '/transaction/payjoin/session');
    expect(opened?.queryParameters['view'], 'details');
  });

  testWidgets('reduced motion opens the details view alone', (tester) async {
    final bloc = await pump(tester, reduced: true);
    bloc.emit(payjoin(PayjoinStatus.proposed));
    await settle(tester);
    expect(opened?.path, '/transaction/payjoin/session');
    expect(opened?.queryParameters['view'], 'details');
  });

  testWidgets('an expired payjoin keeps its explanation and recovery', (
    tester,
  ) async {
    final bloc = await pump(tester, reduced: false);
    final now = DateTime.now();
    bloc.emit(
      ReceiveState(
        type: ReceiveType.bitcoin,
        wallet: _wallet(),
        revealedAddressGeneration: 1,
        showPaymentAnimations: true,
        failure: const ReceiveAddressUnavailableFailure(),
        payjoin: _session(
          PayjoinStatus.expired,
          hasProposal: false,
          now: now.subtract(const Duration(hours: 1)),
        ),
      ),
    );
    await settle(tester);
    expect(find.byType(ReceivePayjoinFallbackScreen), findsOneWidget);
    expect(find.byType(BullPaymentTransition), findsNothing);
    expect(find.byType(BullPaymentViewSwitch), findsNothing);
    expect(find.text('Payjoin timed out'), findsOneWidget);
    expect(find.text('Receive payment normally'), findsOneWidget);
    expect(find.text('View Details'), findsNothing);
    expect(opened, isNull);
  });

  testWidgets('an aborted payjoin explains the fallback and opens details', (
    tester,
  ) async {
    final bloc = await pump(tester, reduced: false);
    bloc.emit(payjoin(PayjoinStatus.aborted));
    await settle(tester);
    expect(find.byType(ReceivePayjoinFallbackScreen), findsOneWidget);
    expect(find.text('Received Without Payjoin'), findsOneWidget);
    final details = find.text('View Details');
    expect(details, findsOneWidget);
    await tester.tap(details);
    await settle(tester);
    expect(opened?.path, '/transaction/payjoin/session');
    expect(opened?.queryParameters['view'], 'details');
  });
}
