import 'package:swaps/swaps.dart';
import 'package:primitives/primitives.dart';
import 'package:swap_feature/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockSaveAutoSwapSettingsUsecase extends Mock
    implements AutoSwapSettings {}

/// A wallet id is the descriptor origin, so it embeds the master key
/// fingerprint. Routed through the failing path below so the failure can be
/// searched for it: it must never reach [Failure.logMessage], which any
/// consumer may log or render.
const _sentinelWalletId = 'wpkh([da7ab10b/84h/0h/0h])';

const _settings = AutoSwap(
  enabled: true,
  balanceThresholdSats: 100000,
  triggerBalanceSats: 200000,
  recipientWalletId: _sentinelWalletId,
);

void main() {
  late MockSaveAutoSwapSettingsUsecase saveCore;
  late SaveAutoswapSettingsUsecase usecase;

  setUpAll(() => registerFallbackValue(const AutoSwap()));

  setUp(() {
    saveCore = MockSaveAutoSwapSettingsUsecase();
    usecase = SaveAutoswapSettingsUsecase(saveCore);
  });

  AutoswapFailure failureOf(Result<void, AutoswapFailure> result) {
    expect(result, isA<Err<void, AutoswapFailure>>());
    return (result as Err<void, AutoswapFailure>).failure;
  }

  group('SaveAutoswapSettingsUsecase', () {
    test('delegates the settings to the shared usecase', () async {
      when(() => saveCore.saveAutoSwap(any(), network: LiquidNetwork.mainnet))
          .thenAnswer((_) async => const Ok(null));

      final result = await usecase.execute(
        _settings,
        network: LiquidNetwork.mainnet,
      );

      expect(result, isA<Ok<void, AutoswapFailure>>());
      verify(
        () => saveCore.saveAutoSwap(_settings, network: LiquidNetwork.mainnet),
      ).called(1);
    });

    test('refuses settings the entity rejects, without writing', () async {
      // The boundary validates so no caller can persist broken settings.
      final result = await usecase.execute(
        _settings.copyWith(balanceThresholdSats: 1000),
        network: LiquidNetwork.mainnet,
      );

      expect(failureOf(result), isA<AutoswapBalanceThresholdTooLowFailure>());
      verifyNever(
        () => saveCore.saveAutoSwap(any(), network: LiquidNetwork.mainnet),
      );
    });

    test(
      'writes disabled settings even when their thresholds are invalid',
      () async {
        when(() => saveCore.saveAutoSwap(any(), network: LiquidNetwork.mainnet))
            .thenAnswer((_) async => const Ok(null));
        final disabled = _settings.copyWith(
          enabled: false,
          recipientWalletId: null,
          balanceThresholdSats: 1,
          triggerBalanceSats: 1,
          feeThresholdPercent: 99,
        );

        final result = await usecase.execute(
          disabled,
          network: LiquidNetwork.mainnet,
        );

        expect(result, isA<Ok<void, AutoswapFailure>>());
        verify(
          () => saveCore.saveAutoSwap(disabled, network: LiquidNetwork.mainnet),
        ).called(1);
      },
    );

    test('maps each violation to its failure', () async {
      expect(
        failureOf(
          await usecase.execute(
            _settings.copyWith(recipientWalletId: null),
            network: LiquidNetwork.mainnet,
          ),
        ),
        isA<AutoswapRecipientWalletRequiredFailure>(),
      );
      expect(
        failureOf(
          await usecase.execute(
            _settings.copyWith(triggerBalanceSats: 1),
            network: LiquidNetwork.mainnet,
          ),
        ),
        isA<AutoswapTriggerBalanceTooLowFailure>(),
      );
      expect(
        failureOf(
          await usecase.execute(
            _settings.copyWith(feeThresholdPercent: 99),
            network: LiquidNetwork.mainnet,
          ),
        ),
        isA<AutoswapFeeThresholdTooHighFailure>(),
      );
      verifyNever(
        () => saveCore.saveAutoSwap(any(), network: LiquidNetwork.mainnet),
      );
    });

    test('maps a failing write to SaveFailure, keeping the raw reason out of '
        'the failure', () async {
      when(
        () => saveCore.saveAutoSwap(any(), network: LiquidNetwork.mainnet),
      ).thenAnswer((_) async => const Err(SwapsStorageFailure('_Exception')));

      final result = await usecase.execute(
        _settings,
        network: LiquidNetwork.mainnet,
      );

      expect(result, isA<Err<void, AutoswapFailure>>());
      final failure = (result as Err<void, AutoswapFailure>).failure;
      expect(failure, isA<AutoswapSettingsSaveFailure>());
      // Type only. This assertion is what makes swapping `e.runtimeType` for
      // `e.toString()` fail loudly instead of shipping a leak.
      expect(failure.logMessage, '_Exception');
      expect(failure.logMessage, isNot(contains(_sentinelWalletId)));
      expect(failure.logMessage, isNot(contains('xprv')));
    });
  });
}
