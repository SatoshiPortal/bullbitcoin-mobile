import 'dart:async';

import 'package:access/access.dart' show AppUnlockRouteData;
import 'package:bb_mobile/app.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:startup/startup.dart';
import 'package:transactions/routes.dart';
import 'package:transactions/testing.dart';

import '../../../features/transactions/test/presentation/animation_fixtures.dart';
import '../../../features/transactions/test/presentation/details_cubit_fixture.dart';

class _Wallets extends Mock implements GetTransactionWalletUsecase {}

class _WalletTx extends Mock implements GetWalletTransactionUsecase {}

class _WalletEvents extends Mock
    implements WatchWalletTransactionByTxIdUsecase {}

class _Sessions extends Fake implements PayjoinSessions {
  final PayjoinSession session;

  _Sessions(this.session);

  @override
  Future<Result<PayjoinSession?, PayjoinFailure>> byId(
    String sessionId,
  ) async => Ok(sessionId == session.id ? session : null);

  @override
  Stream<Result<PayjoinSession, PayjoinFailure>> watch({
    Set<String>? sessionIds,
    BitcoinNetwork? network,
  }) => const Stream.empty();
}

class _Storage extends Fake implements PayjoinLifecycle {
  @override
  final Payjoin payjoin;
  final Future<void> stopped;

  _Storage(this.payjoin, this.stopped);

  @override
  Future<Result<void, PayjoinFailure>> resume() async => const Ok(null);

  @override
  Future<void> dispose() => stopped;
}

void main() {
  testWidgets('restoring Payjoin details waits for storage after unlock', (
    tester,
  ) async {
    const txId = 'proposal';
    final pending = walletTx(txId, incoming: true);
    final confirmed = walletTx(txId, incoming: true, confirmed: true);
    var current = pending;
    final session = receiverSession(PayjoinStatus.completed, txId: txId);
    final stop = Completer<void>();
    final unused = Payjoin.unavailable(
      const PayjoinUnavailableFailure('Unused test roles'),
    );
    final payjoin = Payjoin(
      sender: unused.sender,
      receiver: unused.receiver,
      sessions: _Sessions(session),
      policy: unused.policy,
      diagnostics: unused.diagnostics,
    );
    var opens = 0;
    final lifecycle = RecoverablePayjoin(
      () async => Ok(
        _Storage(payjoin, ++opens == 1 ? stop.future : Future<void>.value()),
      ),
    );
    final startup = ForegroundWalletStartup(
      initialize: () async => const Ok(null),
      startWatchers: () {},
      payjoin: () => lifecycle,
      engines: SessionEngines([
        SessionEngine(
          name: 'payjoin',
          suspend: lifecycle.suspend,
          resume: () {
            lifecycle.reopen();
            unawaited(lifecycle.resume());
          },
        ),
      ]),
    );
    var disposed = false;
    addTearDown(() async {
      if (disposed) return;
      if (!stop.isCompleted) stop.complete();
      await startup.dispose();
      await lifecycle.dispose();
    });
    await startup.start();
    final wallets = _Wallets();
    final walletTxs = _WalletTx();
    final walletEvents = _WalletEvents();
    when(() => wallets.execute('wallet')).thenAnswer(
      (_) async => Ok(
        walletRegistrationForTesting(
          id: 'wallet',
          network: BitcoinNetwork.testnet,
        ),
      ),
    );
    when(() => walletTxs.execute(txId: txId, walletId: 'wallet', sync: true))
        .thenAnswer((_) async => Ok(current));
    when(() => walletEvents.execute(txId: txId, walletId: 'wallet'))
        .thenAnswer((_) => const Stream.empty());

    final destination = Uri.parse('/transaction/payjoin/${session.id}');
    final cubits = <TransactionDetailsCubit>[];
    final router = GoRouter(
      initialLocation: destination.toString(),
      routes: [
        GoRoute(
          path: TransactionsRoute.payjoinTransactionDetails.path,
          builder: (_, route) => BlocProvider(
            lazy: false,
            create: (_) {
              final id = route.pathParameters['payjoinId'] ?? '';
              final cubit = detailsCubitFixture(
                wallets: wallets,
                walletTxs: walletTxs,
                walletEvents: walletEvents,
                sessions: lifecycle.payjoin.sessions,
                untilReopened: lifecycle.untilReopened,
              )..initByPayjoinId(id);
              cubits.add(cubit);
              return cubit;
            },
            child: const SizedBox.shrink(),
          ),
        ),
        GoRoute(
          name: AppUnlockRouteData.name,
          path: AppUnlockRouteData.path,
          builder: (_, route) {
            final unlock = route.extra as AppUnlockRouteData;
            return Scaffold(
              body: TextButton(
                onPressed: () {
                  startup.onLockChanged(false);
                  unlock.onSuccess?.call();
                },
                child: const Text('Unlock'),
              ),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(cubits.single.state.walletTransaction, pending);

    startup.onLockChanged(true);
    returnAfterWalletUnlock(router, destination, startup).go(router);
    await tester.pumpAndSettle();
    expect(cubits, hasLength(1));
    current = confirmed;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();

    expect(router.routerDelegate.currentConfiguration.uri, destination);
    expect(cubits, hasLength(2));
    expect(opens, 1);
    expect(
      cubits.last.state.loadFailure,
      isNull,
      reason: cubits.last.state.loadFailure?.logMessage,
    );

    stop.complete();
    await tester.pumpAndSettle();
    expect(opens, 2);
    expect(cubits.last.state.loadFailure, isNull);
    expect(cubits.last.state.walletTransaction, confirmed);
    await tester.pumpWidget(const SizedBox.shrink());
    await startup.dispose();
    await lifecycle.dispose();
    disposed = true;
  });
}
