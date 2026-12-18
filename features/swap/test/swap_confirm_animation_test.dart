import 'dart:async';
import 'dart:convert';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:spend/legacy_exceptions.dart';
import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:swap_feature/src/presentation/transfer_confirm_error.dart';
import 'package:swap_feature/src/swap_l10n.dart';
import 'package:swap_feature/src/views/swap_confirm_view.dart';
import 'package:go_router/go_router.dart';
import 'package:swaps/order_swaps.dart' show SwapLockupPendingFailure;
import 'package:swaps/swaps.dart';
import 'package:transactions/routes.dart';

class _MockTransferBloc extends Mock implements TransferBloc {}

/// The confirm page shows the app's swap icon, which the app bundles and this
/// member's own test run does not. Serve that one asset as a transparent pixel;
/// any other missing asset still fails.
final class _AppAssets extends CachingAssetBundle {
  static const _swapIcon = 'assets/icons/swap.png';
  static final _pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  @override
  Future<ByteData> load(String key) async =>
      key == _swapIcon ? ByteData.sublistView(_pixel) : rootBundle.load(key);
}

void main() {
  Future<
    ({
      _MockTransferBloc bloc,
      StreamController<TransferState> states,
      List<String> opened,
      TransferState Function() state,
      void Function(TransferState) emit,
    })
  >
  pumpConfirm(
    WidgetTester tester, {
    required bool? animations,
    bool reduced = false,
    bool hideAmounts = false,
    bool sameChain = false,
    bool external = false,
  }) async {
    final bloc = _MockTransferBloc();
    final states = StreamController<TransferState>.broadcast();
    addTearDown(states.close);
    final swap = Swap.chain(
      id: 'swap',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.pending,
      network: BitcoinNetwork.testnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'wallet',
      receiveWalletId: 'receive-wallet',
      receiveAddress: external ? 'liquid-external-destination' : null,
      paymentAddress: 'address',
      paymentAmount: 1000,
      fees: const SwapFees(lockupFee: 17, claimFee: 23, boltzFee: 2),
    ) as ChainSwap;
    var state = TransferState(
      fromWallet: SwapWallet(
        walletRegistrationForTesting(
          id: 'wallet',
          network: BitcoinNetwork.testnet,
        ),
        BigInt.from(10000),
        false,
      ),
      toWallet: external
          ? null
          : SwapWallet(
              walletRegistrationForTesting(
                id: 'receive-wallet',
                network: sameChain
                    ? BitcoinNetwork.testnet
                    : LiquidNetwork.testnet,
              ),
              null,
              false,
            ),
      swap: sameChain ? null : swap,
      sendToExternal: external,
      signedPsbt: sameChain ? 'prepared' : '',
      preparedBitcoinRecipientSat: sameChain ? 975 : null,
      bitcoinAbsoluteFeesSat: sameChain ? 17 : null,
      amount: '1000',
      showPaymentAnimations: animations,
    );
    when(() => bloc.state).thenAnswer((_) => state);
    when(() => bloc.canRetryRejectedOrderPayin).thenReturn(false);
    when(() => bloc.stream).thenAnswer((_) => states.stream);
    when(() => bloc.add(const TransferEvent.confirmed())).thenReturn(null);
    final opened = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => BlocProvider<TransferBloc>.value(
            value: bloc,
            child: const SwapConfirmView(),
          ),
        ),
        GoRoute(
          name: TransactionsRoute.swapTransactionDetails.name,
          path: TransactionsRoute.swapTransactionDetails.path,
          builder: (_, routeState) {
            opened.add(routeState.uri.toString());
            return const Text('details');
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: AppTheme.themeData(AppThemeType.dark),
        locale: const Locale('en'),
        localizationsDelegates: BullUiLocalizations.localizationsDelegates,
        builder: (_, child) => MediaQuery(
          data: MediaQueryData(
            size: tester.view.physicalSize / tester.view.devicePixelRatio,
            reduceMotion: reduced,
          ),
          child: DefaultAssetBundle(
            bundle: _AppAssets(),
            child: BullAmountScope(
              snapshot: BullAmountSnapshot(
                unit: BitcoinUnit.sats,
                hideAmounts: hideAmounts,
                isReady: true,
              ),
              writeUnit: (_) async => true,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
        routerConfig: router,
      ),
    );
    expect(find.byType(SwapConfirmPage), findsOneWidget);
    return (
      bloc: bloc,
      states: states,
      opened: opened,
      state: () => state,
      emit: (next) {
        state = next;
        states.add(next);
      },
    );
  }

  Finder buttonWithLabel(String label) => find.byWidgetPredicate(
    (widget) => widget is BullButton && widget.label == label,
  );

  BullButton confirmButton(WidgetTester tester) => tester.widget<BullButton>(
    buttonWithLabel(swapCopy('en').coreScreensConfirmButton),
  );

  testWidgets('internal review keeps hidden amounts out of the UI', (
    tester,
  ) async {
    await pumpConfirm(tester, animations: true, hideAmounts: true);
    await tester.pumpAndSettle();
    expect(find.text('+975'), findsNothing);
    expect(find.text('−1,017 sats'), findsNothing);
    final fees = tester.widget<BullTextLink>(
      find.byWidgetPredicate(
        (widget) => widget is BullTextLink && widget.text.endsWith(' sats'),
      ),
    );
    expect(fees.text, '** sats');
    fees.onTap();
    await tester.pumpAndSettle();
    final sheet = tester.widget<BullFeeSheet>(find.byType(BullFeeSheet));
    expect(sheet.total.value, '** sats');
    expect(sheet.afterTotal.map((line) => line.value), [
      '** sats',
      '** sats',
      '** sats',
    ]);
  });

  testWidgets('same-chain Move reviews the prepared credit and fee priority', (
    tester,
  ) async {
    await pumpConfirm(tester, animations: true, sameChain: true);
    await tester.pumpAndSettle();
    expect(find.text('+975'), findsOneWidget);
    expect(find.text('−992 sats'), findsOneWidget);
    expect(
      find.text(swapCopy('en').coreScreensFeePriorityLabel),
      findsOneWidget,
    );
    expect(find.text('Transfer ID'), findsNothing);
  });

  testWidgets(
    'external Move shows signed principal and a copy-only transfer ID',
    (tester) async {
      await pumpConfirm(tester, animations: true, external: true);
      await tester.pumpAndSettle();
      expect(find.text('−1,000'), findsOneWidget);
      expect(find.text('Transfer ID'), findsOneWidget);
      final identifier = tester.widget<BullCopyValue>(
        find.byType(BullCopyValue),
      );
      expect(identifier.value, 'swap');
      await tester.tap(
        find.text(bullShortIdentifier('liquid-external-destination')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BullIdentifierSheet), findsOneWidget);
      final sheet = tester.widget<BullIdentifierSheet>(
        find.byType(BullIdentifierSheet),
      );
      expect(sheet.title, 'To');
      expect(sheet.value, 'liquid-external-destination');
      expect(sheet.onShare, isNotNull);
    },
  );

  testWidgets('confirmation never plays a payment transition', (tester) async {
    final rig = await pumpConfirm(tester, animations: true);
    await tester.pumpAndSettle();
    confirmButton(tester).onPressed();
    await tester.pump();
    expect(find.byType(BullPaymentTransition), findsNothing);
    rig.emit(rig.state().copyWith(isConfirming: true));
    await tester.pump();
    expect(find.byType(BullPaymentTransition), findsNothing);
    // The details own the status from the confirmation on; this page never
    // plays it.
    expect(rig.opened, hasLength(1));
    expect(rig.opened.single, isNot(contains('view=details')));
  });

  testWidgets('a pre-broadcast failure no longer strands the confirmation', (
    tester,
  ) async {
    final rig = await pumpConfirm(tester, animations: true);
    await tester.pumpAndSettle();
    confirmButton(tester).onPressed();
    await tester.pump();
    // The handoff already happened: the details, not this page, report the
    // swap that never funded.
    expect(rig.opened, hasLength(1));
    rig.emit(rig.state().copyWith(isConfirming: true));
    await tester.pump();
    rig.emit(
      rig.state().copyWith(
        isConfirming: false,
        txId: '',
        buildTransactionException: BuildTransactionException(
          selectedCoinsUnavailableCode,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BullPaymentTransition), findsNothing);
    expect(rig.opened, hasLength(1));
  });

  testWidgets('confirmation hands off to the status view before the funding '
      'broadcast', (tester) async {
    final rig = await pumpConfirm(tester, animations: true);
    await tester.pumpAndSettle();
    confirmButton(tester).onPressed();
    await tester.pump();
    // The swap id is the durable identity: the details start the status now,
    // with no funding txid, and never wait for a tap.
    expect(rig.opened, hasLength(1));
    expect(rig.opened.single, contains('/transaction/swap/swap'));
    expect(rig.opened.single, isNot(contains('view=details')));
    rig.emit(rig.state().copyWith(isConfirming: false, txId: 'funding'));
    await tester.pumpAndSettle();
    expect(rig.opened, hasLength(1));
  });

  testWidgets('animations off: the confirmation opens the details view', (
    tester,
  ) async {
    final rig = await pumpConfirm(tester, animations: false);
    await tester.pumpAndSettle();
    confirmButton(tester).onPressed();
    await tester.pump();
    rig.emit(rig.state().copyWith(isConfirming: true));
    await tester.pump();
    expect(rig.opened, hasLength(1));
    rig.emit(rig.state().copyWith(isConfirming: false, txId: 'funding'));
    await tester.pumpAndSettle();
    expect(find.byType(BullPaymentTransition), findsNothing);
    expect(rig.opened, hasLength(1));
    expect(rig.opened.single, contains('view=details'));
  });

  testWidgets('reduced motion opens the details view alone', (tester) async {
    final rig = await pumpConfirm(tester, animations: true, reduced: true);
    await tester.pumpAndSettle();
    confirmButton(tester).onPressed();
    await tester.pump();
    rig.emit(rig.state().copyWith(isConfirming: false, txId: 'funding'));
    await tester.pumpAndSettle();
    expect(rig.opened, hasLength(1));
    expect(rig.opened.single, contains('view=details'));
  });

  testWidgets('a pending lockup continues to the details, no status button', (
    tester,
  ) async {
    final rig = await pumpConfirm(tester, animations: true);
    await tester.pumpAndSettle();
    rig.emit(
      rig.state().copyWith(swapFailure: const SwapLockupPendingFailure()),
    );
    await tester.pumpAndSettle();
    final copy = swapCopy('en');
    expect(find.text('View status'), findsNothing);
    expect(find.text('View details'), findsNothing);
    final button = tester.widget<BullButton>(
      buttonWithLabel(copy.swapContinueButton),
    );
    expect(buttonWithLabel(copy.swapContinueButton), findsOneWidget);
    button.onPressed();
    await tester.pumpAndSettle();
    expect(rig.opened, hasLength(1));
    expect(rig.opened.single, contains('view=details'));
  });

  testWidgets('unknown preference: confirmation waits for it', (tester) async {
    final rig = await pumpConfirm(tester, animations: null);
    await tester.pumpAndSettle();
    BullButton button() => confirmButton(tester);
    button().onPressed();
    await tester.pump();
    verifyNever(() => rig.bloc.add(const TransferEvent.confirmed()));
    rig.emit(rig.state().copyWith(showPaymentAnimations: false));
    await tester.pumpAndSettle();
    button().onPressed();
    await tester.pump();
    verify(() => rig.bloc.add(const TransferEvent.confirmed())).called(1);
    // The preference is known now, so the confirmation hands off on the
    // details view.
    expect(rig.opened, hasLength(1));
    expect(rig.opened.single, contains('view=details'));
    expect(find.byType(BullPaymentTransition), findsNothing);
  });
}
