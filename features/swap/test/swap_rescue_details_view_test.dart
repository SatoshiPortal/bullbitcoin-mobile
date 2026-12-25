import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullButton,
        BullNotice,
        bullUiLocalizationsDelegates;
import 'package:swap_pages/swap_pages.dart'
    show SwapLocalizations, SwapRescuePage;
import 'package:bull_ui/testing.dart' show testBullExtensions;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:swap_feature/src/presentation/swap_rescue_cubit.dart';
import 'package:swap_feature/src/views/swap_rescue_details_view.dart';
import 'package:swaps/swaps.dart';

class _RescueCubit extends Mock implements SwapRescueCubit {}

RestorableSwap _restorable({
  required bool existsLocally,
  bool locallyUnresolved = false,
}) => RestorableSwap(
  swap: RestoredSwap(
    id: 'swap-1',
    kind: RestoredSwapKind.crossChain,
    status: SwapStatus.pending,
    recoverable: true,
    amountSat: 100,
    createdAt: DateTime.utc(2026),
    fromAsset: 'BTC',
    toAsset: 'L-BTC',
  ),
  existsLocally: existsLocally,
  locallyUnresolved: locallyUnresolved,
);

void main() {
  Future<BullButton> pumpButton(
    WidgetTester tester,
    RestorableSwap restorable,
  ) async {
    final cubit = _RescueCubit();
    when(() => cubit.state).thenReturn(
      const SwapRescueState(
        status: SwapRescueStatus.ready,
        selectedWalletId: 'wallet',
      ),
    );
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.close()).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          SwapLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: ThemeData(extensions: testBullExtensions),
        builder: (_, child) => BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => false,
          child: child ?? const SizedBox.shrink(),
        ),
        home: BlocProvider<SwapRescueCubit>.value(
          value: cubit,
          child: SwapRescueDetailsView(restorable: restorable),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(SwapRescuePage), findsOneWidget);
    return tester.widget<BullButton>(find.byType(BullButton));
  }

  Future<void> pumpState(WidgetTester tester, SwapRescueState state) async {
    final cubit = _RescueCubit();
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.close()).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          SwapLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: ThemeData(extensions: testBullExtensions),
        builder: (_, child) => BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => false,
          child: child ?? const SizedBox.shrink(),
        ),
        home: BlocProvider<SwapRescueCubit>.value(
          value: cubit,
          child: SwapRescueDetailsView(
            restorable: _restorable(existsLocally: false),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  BullButton button(WidgetTester tester, String label) => tester
      .widget<BullButton>(find.widgetWithText(BullButton, label.toUpperCase()));

  testWidgets('the amounts locked on chain are shown before the rescue', (
    tester,
  ) async {
    await pumpState(
      tester,
      const SwapRescueState(
        status: SwapRescueStatus.ready,
        selectedWalletId: 'wallet',
        lockupStatus: SwapRescueLockupStatus.loaded,
        lockup: RescueLockupAmounts(
          providerLockupSat: 99000,
          ownLockupSat: 100000,
        ),
      ),
    );

    expect(find.text('Locked for you'), findsOneWidget);
    expect(find.text('You locked'), findsOneWidget);
    expect(find.textContaining('99'), findsWidgets);
    expect(find.text('Amount is lower than expected'), findsNothing);
    expect(button(tester, 'Restore').disabled, isFalse);
  });

  testWidgets('a short lockup warns and asks for an explicit rescue', (
    tester,
  ) async {
    await pumpState(
      tester,
      const SwapRescueState(
        status: SwapRescueStatus.ready,
        selectedWalletId: 'wallet',
        lockupStatus: SwapRescueLockupStatus.loaded,
        lockup: RescueLockupAmounts(
          providerLockupSat: 1000,
          ownLockupSat: 100000,
        ),
        lockupCheck: RescueAmountCheck.short,
      ),
    );

    expect(find.text('Amount is lower than expected'), findsOneWidget);
    expect(find.widgetWithText(BullButton, 'RESTORE'), findsNothing);
    expect(button(tester, 'Restore anyway').disabled, isFalse);
  });

  testWidgets('a chain swap that cannot be compared asks for an explicit '
      'rescue', (tester) async {
    await pumpState(
      tester,
      const SwapRescueState(
        status: SwapRescueStatus.ready,
        selectedWalletId: 'wallet',
        lockupStatus: SwapRescueLockupStatus.loaded,
        lockup: RescueLockupAmounts(providerLockupSat: 1000),
        lockupCheck: RescueAmountCheck.unverified,
      ),
    );

    expect(find.text('Amount could not be checked'), findsOneWidget);
    expect(find.widgetWithText(BullButton, 'RESTORE'), findsNothing);
    expect(button(tester, 'Restore anyway').disabled, isFalse);
  });

  testWidgets('an unread lockup offers a retry and still allows the rescue', (
    tester,
  ) async {
    await pumpState(
      tester,
      const SwapRescueState(
        status: SwapRescueStatus.ready,
        selectedWalletId: 'wallet',
        lockupStatus: SwapRescueLockupStatus.unavailable,
        lockupCheck: RescueAmountCheck.unverified,
      ),
    );

    expect(find.text('Locked for you'), findsNothing);
    expect(find.text('You locked'), findsNothing);
    expect(find.byType(BullNotice), findsOneWidget);
    expect(button(tester, 'Restore anyway').disabled, isFalse);
    expect(button(tester, 'Check the amount again').disabled, isFalse);
  });

  testWidgets('the rescue waits while the lockup is being read', (
    tester,
  ) async {
    await pumpState(
      tester,
      const SwapRescueState(
        status: SwapRescueStatus.ready,
        selectedWalletId: 'wallet',
        lockupStatus: SwapRescueLockupStatus.loading,
      ),
    );

    expect(button(tester, 'Restore').disabled, isTrue);
  });

  testWidgets('a swap already resolved locally cannot be rescued', (
    tester,
  ) async {
    final button = await pumpButton(tester, _restorable(existsLocally: true));
    expect(button.disabled, isTrue);
  });

  testWidgets('a swap stuck locally can still be rescued', (tester) async {
    final button = await pumpButton(
      tester,
      _restorable(existsLocally: true, locallyUnresolved: true),
    );
    expect(button.disabled, isFalse);
  });

  testWidgets('a swap unknown locally can be rescued', (tester) async {
    final button = await pumpButton(tester, _restorable(existsLocally: false));
    expect(button.disabled, isFalse);
  });
}
