import 'dart:async';

import 'package:secrets/testing.dart';
import 'package:swaps/swaps.dart';
import 'package:primitives/primitives.dart';
import 'package:swap_feature/testing.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockLoadAutoswapSettingsUsecase extends Mock
    implements LoadAutoswapSettingsUsecase {}

class MockSaveAutoswapSettingsUsecase extends Mock
    implements SaveAutoswapSettingsUsecase {}

final _wallet = SwapWallet(
  walletRegistrationForTesting(id: 'btc', network: BitcoinNetwork.mainnet),
  null,
  false,
);

void main() {
  late MockLoadAutoswapSettingsUsecase load;
  late MockSaveAutoswapSettingsUsecase save;

  setUpAll(() {
    registerFallbackValue(const AutoSwap());
    registerFallbackValue(LiquidNetwork.mainnet);
  });

  AutoSwapSettingsCubit buildCubit({Stream<bool>? environmentTransitions}) =>
      AutoSwapSettingsCubit(
        loadAutoswapSettingsUsecase: load,
        saveAutoswapSettingsUsecase: save,
        environmentTransitions: environmentTransitions,
      );

  /// A cubit with a loaded, valid form, ready for a save.
  Future<AutoSwapSettingsCubit> loadedCubit({
    BitcoinUnit unit = BitcoinUnit.sats,
    int balanceThresholdSats = 100000,
    int triggerBalanceSats = 250000,
    bool showWarning = false,
    Stream<bool>? environmentTransitions,
  }) async {
    when(() => load.execute()).thenAnswer(
      (_) async => Ok((
        network: LiquidNetwork.mainnet,
        settings: AutoSwap(
          enabled: true,
          balanceThresholdSats: balanceThresholdSats,
          triggerBalanceSats: triggerBalanceSats,
          feeThresholdPercent: 3,
          recipientWalletId: 'btc',
          showWarning: showWarning,
        ),
        bitcoinUnit: unit,
        bitcoinWallets: <SwapWallet>[_wallet],
        recipientWalletId: 'btc',
      )),
    );
    final cubit = buildCubit(environmentTransitions: environmentTransitions);
    await cubit.loadSettings();
    return cubit;
  }

  setUp(() {
    load = MockLoadAutoswapSettingsUsecase();
    save = MockSaveAutoswapSettingsUsecase();
    when(
      () => save.execute(
        any(),
        network: any(named: 'network'),
        canCommit: any(named: 'canCommit'),
      ),
    ).thenAnswer((_) async => const Ok(null));
  });

  group('AutoSwapSettingsCubit loading', () {
    test('retains the loaded settings during a same-network reload', () async {
      final cubit = await loadedCubit();
      final settings = cubit.state.settings;
      final wallets = cubit.state.availableBitcoinWallets;
      final pending =
          Completer<Result<AutoswapSettingsData, AutoswapFailure>>();
      when(() => load.execute()).thenAnswer((_) => pending.future);

      final reloading = cubit.loadSettings();
      try {
        expect(cubit.state.loading, isTrue);
        expect(cubit.state.settings, settings);
        expect(cubit.state.availableBitcoinWallets, wallets);
      } finally {
        pending.complete(const Err(AutoswapSettingsUnavailableFailure()));
        await reloading;
        await cubit.close();
      }
    });

    test('populates the form from the loaded settings', () async {
      final cubit = await loadedCubit();

      expect(cubit.state.loading, isFalse);
      expect(cubit.state.failure, isNull);
      expect(cubit.state.amountThresholdInput, '100000');
      expect(cubit.state.triggerBalanceSatsInput, '250000');
      expect(cubit.state.enabledToggle, isTrue);
      expect(cubit.state.selectedBitcoinWalletId, 'btc');
      await cubit.close();
    });

    test('holds the typed failure when loading fails', () async {
      // Before this migration the cubit stored an l10n key name that no widget
      // ever read, so a load failure was invisible.
      when(() => load.execute()).thenAnswer(
        (_) async =>
            const Err(AutoswapSettingsUnavailableFailure('_Exception')),
      );
      final cubit = buildCubit();

      await cubit.loadSettings();

      expect(cubit.state.failure, isA<AutoswapSettingsUnavailableFailure>());
      expect(cubit.state.loading, isFalse);
      await cubit.close();
    });
  });

  group('AutoSwapSettingsCubit saving', () {
    test(
      'editing a legacy unconfirmed form does not enable auto swap',
      () async {
        final cubit = await loadedCubit(showWarning: true);
        cubit.onFeeThresholdChanged('4');
        await cubit.updateSettings();

        final saved =
            verify(
                  () => save.execute(
                    captureAny(),
                    network: LiquidNetwork.mainnet,
                    canCommit: any(named: 'canCommit'),
                  ),
                ).captured.single
                as AutoSwap;
        expect(saved.enabled, isFalse);
        expect(saved.feeThresholdPercent, 4);
        await cubit.close();
      },
    );

    test('debounces edits across fields and flushes on Back', () {
      fakeAsync((clock) {
        late AutoSwapSettingsCubit cubit;
        unawaited(loadedCubit().then((loaded) => cubit = loaded));
        clock.flushMicrotasks();
        cubit.onFeeThresholdChanged('1,5');
        cubit.scheduleSave();
        clock.elapse(const Duration(milliseconds: 400));
        cubit.onTriggerBalanceChanged('300000');
        cubit.scheduleSave();
        clock.elapse(const Duration(milliseconds: 499));
        verifyNever(
          () => save.execute(
            any(),
            network: any(named: 'network'),
            canCommit: any(named: 'canCommit'),
          ),
        );
        clock.elapse(const Duration(milliseconds: 1));
        final saved =
            verify(
                  () => save.execute(
                    captureAny(),
                    network: LiquidNetwork.mainnet,
                    canCommit: any(named: 'canCommit'),
                  ),
                ).captured.single
                as AutoSwap;
        expect(saved.feeThresholdPercent, 1.5);
        expect(saved.triggerBalanceSats, 300000);

        cubit.onFeeThresholdChanged('2');
        cubit.scheduleSave();
        unawaited(cubit.leaveAfterCurrentWrite());
        clock.flushMicrotasks();
        final flushed =
            verify(
                  () => save.execute(
                    captureAny(),
                    network: LiquidNetwork.mainnet,
                    canCommit: any(named: 'canCommit'),
                  ),
                ).captured.single
                as AutoSwap;
        expect(flushed.feeThresholdPercent, 2);
        clock.elapse(const Duration(seconds: 1));
        verifyNoMoreInteractions(save);
        unawaited(cubit.close());
        clock.flushMicrotasks();
      });
    });

    test(
      'a network transition revokes writes while Back is flushing',
      () async {
        final transitions = StreamController<bool>.broadcast(sync: true);
        addTearDown(transitions.close);
        final cubit = await loadedCubit(
          environmentTransitions: transitions.stream,
        );
        final settled = Completer<Result<void, AutoswapFailure>>();
        final started = Completer<bool Function()>();
        when(
          () => save.execute(
            any(),
            network: LiquidNetwork.mainnet,
            canCommit: any(named: 'canCommit'),
          ),
        ).thenAnswer((call) {
          started.complete(call.namedArguments[#canCommit] as bool Function());
          return settled.future;
        });
        final saving = cubit.updateSettings();
        final canCommit = await started.future;
        cubit.onFeeThresholdChanged('4');
        cubit.scheduleSave();
        final leaving = cubit.leaveAfterCurrentWrite();
        try {
          expect(canCommit(), isTrue);
          transitions.add(true);
          transitions.add(false);
          expect(canCommit(), isFalse);
        } finally {
          settled.complete(const Ok(null));
          await saving;
          await leaving;
          await cubit.close();
        }
        verify(
          () => save.execute(
            any(),
            network: any(named: 'network'),
            canCommit: any(named: 'canCommit'),
          ),
        ).called(1);
      },
    );

    test('a network transition cancels pending and in-flight saves', () async {
      final transitions = StreamController<bool>.broadcast(sync: true);
      addTearDown(transitions.close);
      final cubit = await loadedCubit(
        environmentTransitions: transitions.stream,
      );
      addTearDown(cubit.close);
      final pending = Completer<Result<void, AutoswapFailure>>();
      final started = Completer<bool Function()>();
      when(
        () => save.execute(
          any(),
          network: LiquidNetwork.mainnet,
          canCommit: any(named: 'canCommit'),
        ),
      ).thenAnswer((call) {
        started.complete(call.namedArguments[#canCommit] as bool Function());
        return pending.future;
      });
      final saving = cubit.updateSettings();
      final canCommit = await started.future;
      expect(canCommit(), isTrue);
      cubit.onTriggerBalanceChanged('300000');
      cubit.scheduleSave(delay: Duration.zero);
      transitions.add(true);
      expect(canCommit(), isFalse);
      expect(cubit.state.settings, isNull);
      pending.complete(const Ok(null));
      await saving;
      await Future<void>.delayed(Duration.zero);
      verify(
        () => save.execute(
          any(),
          network: LiquidNetwork.mainnet,
          canCommit: any(named: 'canCommit'),
        ),
      ).called(1);
      verifyNoMoreInteractions(save);
    });

    test(
      'does not start a newer write before the current one settles',
      () async {
        final cubit = await loadedCubit();
        final first = Completer<Result<void, AutoswapFailure>>();
        final started = <double>[];
        when(
          () => save.execute(
            any(),
            network: LiquidNetwork.mainnet,
            canCommit: any(named: 'canCommit'),
          ),
        ).thenAnswer((call) async {
          final fee =
              (call.positionalArguments.single as AutoSwap).feeThresholdPercent;
          started.add(fee);
          return fee == 3 ? first.future : const Ok(null);
        });

        final oldSave = cubit.updateSettings();
        await Future<void>.delayed(Duration.zero);
        expect(started, [3]);
        cubit.onFeeThresholdChanged('4');
        final newSave = cubit.updateSettings();
        await Future<void>.delayed(Duration.zero);
        try {
          expect(started, [3]);
        } finally {
          first.complete(const Ok(null));
          await Future.wait([oldSave, newSave]);
          await cubit.close();
        }
        expect(started, [3, 4]);
      },
    );

    test('persists the converted sats on a valid form', () async {
      final cubit = await loadedCubit();

      await cubit.updateSettings();

      expect(cubit.state.successfullySaved, isTrue);
      final saved =
          verify(
                () => save.execute(
                  captureAny(),
                  network: LiquidNetwork.mainnet,
                  canCommit: any(named: 'canCommit'),
                ),
              ).captured.single
              as AutoSwap;
      expect(saved.balanceThresholdSats, 100000);
      expect(saved.triggerBalanceSats, 250000);
      expect(saved.recipientWalletId, 'btc');
      await cubit.close();
    });

    test('converts a btc-denominated form to sats', () async {
      final cubit = await loadedCubit(unit: BitcoinUnit.btc);
      // 0.001 BTC target, 0.002 BTC trigger
      cubit.onAmountThresholdChanged('0.001');
      cubit.onTriggerBalanceChanged('0.002');

      await cubit.updateSettings();

      final saved =
          verify(
                () => save.execute(
                  captureAny(),
                  network: LiquidNetwork.mainnet,
                  canCommit: any(named: 'canCommit'),
                ),
              ).captured.last
              as AutoSwap;
      expect(saved.balanceThresholdSats, 100000);
      expect(saved.triggerBalanceSats, 200000);
      await cubit.close();
    });

    test('puts a recipient failure in the shared slot', () async {
      when(
        () => save.execute(
          any(),
          network: any(named: 'network'),
          canCommit: any(named: 'canCommit'),
        ),
      ).thenAnswer(
        (_) async => const Err(AutoswapRecipientWalletRequiredFailure()),
      );
      final cubit = await loadedCubit();

      await cubit.updateSettings();

      expect(
        cubit.state.failure,
        isA<AutoswapRecipientWalletRequiredFailure>(),
      );
      expect(cubit.state.successfullySaved, isFalse);
      await cubit.close();
    });

    test('disabling saves without a recipient wallet', () async {
      // The path the toggle takes when switching auto swap off: it must not
      // demand a recipient, or turning the feature off would be impossible.
      final cubit = await loadedCubit();
      cubit.onWalletSelected(null);

      cubit.onEnabledToggleChanged(false);
      await Future<void>.delayed(Duration.zero);

      final saved =
          verify(
                () => save.execute(
                  captureAny(),
                  network: LiquidNetwork.mainnet,
                  canCommit: any(named: 'canCommit'),
                ),
              ).captured.single
              as AutoSwap;
      expect(saved.enabled, isFalse);
      expect(saved.showWarning, isFalse);
      expect(cubit.state.failure, isNull);
      await cubit.close();
    });

    // The rules themselves live on the AutoSwap entity and are tested there.
    // What the cubit owns is placing the returned failure next to the field it
    // is about, so the form can render it inline.
    test('puts a balance-threshold failure on the amount field', () async {
      when(
        () => save.execute(
          any(),
          network: any(named: 'network'),
          canCommit: any(named: 'canCommit'),
        ),
      ).thenAnswer(
        (_) async => const Err(AutoswapBalanceThresholdTooLowFailure(50000)),
      );
      final cubit = await loadedCubit();

      await cubit.updateSettings();

      expect(
        cubit.state.amountThresholdFailure,
        isA<AutoswapBalanceThresholdTooLowFailure>(),
      );
      expect(cubit.state.failure, isNull);
      expect(cubit.state.successfullySaved, isFalse);
      await cubit.close();
    });

    test('puts a trigger-balance failure on the trigger field', () async {
      when(
        () => save.execute(
          any(),
          network: any(named: 'network'),
          canCommit: any(named: 'canCommit'),
        ),
      ).thenAnswer(
        (_) async => const Err(AutoswapTriggerBalanceTooLowFailure()),
      );
      final cubit = await loadedCubit();

      await cubit.updateSettings();

      expect(
        cubit.state.triggerBalanceFailure,
        isA<AutoswapTriggerBalanceTooLowFailure>(),
      );
      expect(cubit.state.failure, isNull);
      await cubit.close();
    });

    test('puts a fee-threshold failure on the fee field', () async {
      when(
        () => save.execute(
          any(),
          network: any(named: 'network'),
          canCommit: any(named: 'canCommit'),
        ),
      ).thenAnswer(
        (_) async => const Err(AutoswapFeeThresholdTooHighFailure(10)),
      );
      final cubit = await loadedCubit();

      await cubit.updateSettings();

      expect(
        cubit.state.feeThresholdFailure,
        isA<AutoswapFeeThresholdTooHighFailure>(),
      );
      expect(cubit.state.failure, isNull);
      await cubit.close();
    });

    test('falls back to the default fee when the field is empty', () async {
      final cubit = await loadedCubit();
      cubit.onFeeThresholdChanged('');

      await cubit.updateSettings();

      final saved =
          verify(
                () => save.execute(
                  captureAny(),
                  network: LiquidNetwork.mainnet,
                  canCommit: any(named: 'canCommit'),
                ),
              ).captured.single
              as AutoSwap;
      expect(saved.feeThresholdPercent, 3.0);
      await cubit.close();
    });

    test('a save failure does not report success', () async {
      final cubit = await loadedCubit();
      when(
        () => save.execute(
          any(),
          network: any(named: 'network'),
          canCommit: any(named: 'canCommit'),
        ),
      ).thenAnswer(
        (_) async => const Err(AutoswapSettingsSaveFailure('_Exception')),
      );

      await cubit.updateSettings();

      expect(cubit.state.failure, isA<AutoswapSettingsSaveFailure>());
      expect(cubit.state.successfullySaved, isFalse);
      await cubit.close();
    });

    test('writes the network the form was loaded from', () async {
      // The recipient wallet and thresholds belong to the loaded network; the
      // save names it explicitly instead of re-reading the environment, so a
      // switch while the screen is open cannot move them to another network.
      final cubit = await loadedCubit();

      await cubit.updateSettings();

      verify(
        () => save.execute(
          any(),
          network: LiquidNetwork.mainnet,
          canCommit: any(named: 'canCommit'),
        ),
      ).called(1);
      await cubit.close();
    });

    test('never writes a form that was not loaded', () async {
      when(() => load.execute()).thenAnswer(
        (_) async =>
            const Err(AutoswapSettingsUnavailableFailure('_Exception')),
      );
      final cubit = buildCubit();
      await cubit.loadSettings();

      await cubit.updateSettings();

      verifyNever(
        () => save.execute(
          any(),
          network: any(named: 'network'),
          canCommit: any(named: 'canCommit'),
        ),
      );
      expect(cubit.state.failure, isA<AutoswapSettingsUnavailableFailure>());
      expect(cubit.state.successfullySaved, isFalse);
      await cubit.close();
    });
  });

  group('AutoSwapSettingsCubit live validation', () {
    test(
      'flags a below-minimum amount as it is typed, but not an empty field',
      () async {
        final cubit = await loadedCubit();

        cubit.onAmountThresholdChanged('1000');
        expect(
          cubit.state.amountThresholdFailure,
          isA<AutoswapBalanceThresholdTooLowFailure>(),
        );

        // Clearing the field is not an error — the user is still typing.
        cubit.onAmountThresholdChanged('');
        expect(cubit.state.amountThresholdFailure, isNull);
        await cubit.close();
      },
    );

    test('flags a too-low trigger balance as it is typed', () async {
      final cubit = await loadedCubit();

      cubit.onTriggerBalanceChanged('150000');

      expect(
        cubit.state.triggerBalanceFailure,
        isA<AutoswapTriggerBalanceTooLowFailure>(),
      );
      await cubit.close();
    });
  });
}
