import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:receive/receive.dart';
import 'package:secrets/testing.dart';
import 'package:spend/legacy_exceptions.dart';
import 'package:swap_feature/src/swap_feature.dart';
import 'package:swap_feature/src/views/swap_confirm_view.dart';
import 'package:swap_feature/testing.dart';
import 'package:swaps/order_swaps.dart';

class _MockBloc extends Mock implements TransferBloc {}

class _FakeReceive extends Fake implements Receive {}

void main() {
  final from = SwapWallet(
    walletRegistrationForTesting(id: 'send', network: BitcoinNetwork.mainnet),
    null,
    false,
  );
  final to = SwapWallet(
    walletRegistrationForTesting(
      id: 'receive',
      network: BitcoinNetwork.mainnet,
    ),
    null,
    false,
  );

  test('a late cross-chain funding txid cannot take over navigation', () {
    const before = TransferState(sendToExternal: true);
    const after = TransferState(sendToExternal: true, txId: 'funding');
    expect(shouldNavigateOnTransferBroadcast(before, after), isFalse);
  });

  test('a broadcast same-chain transfer hands off to the sending wallet', () {
    expect(
      sameChainTransferBroadcast(
        TransferState(fromWallet: from, toWallet: to, txId: 'tx'),
      ),
      (txId: 'tx', walletId: 'send'),
    );
  });

  test('a same-chain transfer without a transaction has nowhere to go', () {
    expect(
      sameChainTransferBroadcast(TransferState(fromWallet: from, toWallet: to)),
      isNull,
    );
  });

  test('an external send is not a same-chain transfer', () {
    expect(
      sameChainTransferBroadcast(
        TransferState(
          fromWallet: from,
          toWallet: to,
          txId: 'tx',
          sendToExternal: true,
        ),
      ),
      isNull,
    );
  });

  testWidgets(
    'review: true opens Confirm and Back exits; errors pop with snackbar while review: false shows form',
    (t) async {
      registerFallbackValue(const TransferStarted());
      bool seen<W>() => find.byType(W).evaluate().isNotEmpty;
      Future<
        ({
          void Function(TransferState) emit,
          List<TransferEvent> events,
          GoRouter router,
          bool Function() sawForm,
        })
      >
      mount(bool review, [TransferState? show]) async {
        final bloc = _MockBloc();
        final states = StreamController<TransferState>.broadcast();
        final events = <TransferEvent>[];
        var cur = TransferState(isStarting: review, autoReview: review);
        var formSeen = false;
        when(() => bloc.state).thenAnswer((_) => cur);
        when(() => bloc.stream).thenAnswer((_) => states.stream);
        when(() => bloc.isClosed).thenReturn(false);
        when(() => bloc.canRetryRejectedOrderPayin).thenReturn(false);
        when(() => bloc.add(any())).thenAnswer(
          (i) => events.add(i.positionalArguments.first as TransferEvent),
        );
        when(bloc.close).thenAnswer((_) async {});
        final arkLoad = LoadInternalArkTransferUsecase(() => null);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (c, _) => TextButton(
                onPressed: () => SwapNavigation.openTransfer(
                  c,
                  fromWalletId: 's',
                  toWalletId: 'r',
                  max: true,
                  review: review,
                ),
                child: const Text('Go'),
              ),
            ),
            SwapRouter.route(
              createTransfer: () => bloc,
              createArk: () => InternalArkTransferCubit(
                arkLoad,
                ReviewInternalArkTransferUsecase(arkLoad, _FakeReceive()),
              ),
            ),
          ],
        );
        addTearDown(() => router.dispose());
        addTearDown(states.close);
        await t.pumpWidget(
          MaterialApp.router(
            theme: AppTheme.themeData(AppThemeType.light),
            locale: const Locale('en'),
            localizationsDelegates: BullUiLocalizations.localizationsDelegates,
            routerConfig: router,
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('Go'));
        await t.pump();
        if (seen<SwapView>()) formSeen = true;
        if (show != null) states.add(cur = show);
        await t.pump();
        if (seen<SwapView>()) formSeen = true;
        if (!review || show != null) {
          for (var i = 0; i < 5; i++) {
            await t.pump(const Duration(milliseconds: 100));
            if (seen<SwapView>()) formSeen = true;
          }
        }
        return (
          emit: (s) => states.add(cur = s),
          events: events,
          router: router,
          sawForm: () => formSeen,
        );
      }

      final base = TransferState(
        fromWallet: from,
        toWallet: to,
        presetsApplied: true,
        amount: '9500',
        bitcoinAbsoluteFeesSat: 500,
      );
      final rig = await mount(true);
      expect(rig.events, [
        const TransferStarted(
          fromWalletId: 's',
          toWalletId: 'r',
          max: true,
          review: true,
        ),
      ]);
      expect((seen<BullShimmerLine>(), seen<SwapView>()), (true, false));

      rig.emit(base.copyWith(autoReview: true, signedPsbt: 'psbt'));
      await t.pumpAndSettle();
      expect((seen<SwapConfirmView>(), seen<SwapView>()), (true, false));
      rig.emit(
        base.copyWith(
          autoReview: true,
          signedPsbt: 'psbt',
          swapFailure: const SwapNetworkFailure(),
        ),
      );
      await t.pump();
      expect(seen<SwapConfirmView>(), isTrue);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('Go'), findsOneWidget);
      expect(rig.router.canPop(), isFalse);

      for (final (failed, message) in [
        (
          base.copyWith(
            swapCreationException: InsufficientFundsSwapException(),
          ),
          'Insufficient Funds',
        ),
        (
          base.copyWith(
            swapCreationException: SwapCreationException(
              'bitcoin_transaction_build_failed',
            ),
          ),
          'Failed to create swap.',
        ),
        (
          base.copyWith(startError: const SwapNetworkFailure()),
          'Network error. Please try again',
        ),
        (
          base.copyWith(swapFailure: const SwapUnexpectedFailure()),
          'Oops! Something went wrong',
        ),
        (base.copyWith(consolidationRequired: true), 'Consolidate the wallet'),
        (base, 'Failed to create swap.'),
      ]) {
        final run = await mount(true, failed);
        expect(run.sawForm(), isFalse);
        expect(run.router.canPop(), isFalse);
        expect(find.text('Go'), findsOneWidget);
        expect(seen<BullShimmerLine>(), isFalse);
        expect(find.text(message), findsOneWidget);
        BullSnackBar.dismiss();
        await t.pumpAndSettle();
        expect(find.text(message), findsNothing);
      }

      await mount(false);
      expect(seen<SwapView>(), isTrue);
    },
  );
}
