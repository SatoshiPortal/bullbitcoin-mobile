import 'dart:async';

import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../sp_cubit_harness.dart';
import '../sp_test_streams.dart';

import 'package:silent/src/domain/entities/sp_wallet_data.dart';

void main() {
  late SpCubitHarness harness;
  late MockLoadSpWalletDataUsecase loadUsecase;
  late MockWatchSpNotificationsUsecase watchUsecase;
  late MockScanSpWalletUsecase scanUsecase;
  late MockRevokeSpWalletUsecase revokeUsecase;
  late MockGenerateTaprootAddressUsecase generateUsecase;
  late SpCubit cubit;

  final fakeBalance = SilentBalance(
    confirmedSat: Sats.fromInt(10000),
    totalUnifiedSat: Sats.fromInt(10000),
  );

  SpWalletData buildData({
    SilentBalance? balance,
    List<SpPayment>? history,
    int? lastScannedHeight = 800000,
    bool isScanning = false,
  }) => SpWalletData(
    wallet: SilentWallet(
      spAddress: 'sp1qtest',
      balance: balance ?? fakeBalance,
      isScanning: isScanning,
      lastScannedHeight: lastScannedHeight,
    ),
    history: history ?? <SpPayment>[],
    coins: const [],
    network: BitcoinNetwork.regtest,
  );

  SpCubit buildCubit() => harness.build();

  setUp(() {
    harness = SpCubitHarness();
    loadUsecase = harness.loadUsecase;
    watchUsecase = harness.watchUsecase;
    scanUsecase = harness.scanUsecase;
    revokeUsecase = harness.revokeUsecase;
    generateUsecase = harness.generateUsecase;

    when(() => loadUsecase.execute())
        .thenAnswer((_) async => Ok<SpWalletData, SilentFailure>(buildData()));
    when(() => watchUsecase.execute())
        .thenAnswer((_) => openSpNotificationStream());

    cubit = buildCubit();
  });

  tearDown(() async {
    await cubit.close();
  });

  test('initial state is empty', () {
    expect(cubit.state, const SpState());
  });

  test('load() populates address and balance fields from wallet', () async {
    await cubit.load();

    expect(cubit.state.spAddress, 'sp1qtest');
    expect(cubit.state.balance, fakeBalance);
    expect(cubit.state.history, isEmpty);
    expect(cubit.state.lastScannedHeight, 800000);
    expect(cubit.state.isScanning, false);
    expect(cubit.state.isLoading, false);
    expect(cubit.state.network, BitcoinNetwork.regtest);
  });

  test('load() sets isLoading to false after completion', () async {
    await cubit.load();
    // Check state directly; avoids relying on stream delivery timing.
    expect(cubit.state.isLoading, false);
  });

  test('load() sets error on wallet access failure', () async {
    when(() => loadUsecase.execute()).thenAnswer(
      (_) async => const Err<SpWalletData, SilentFailure>(
        SilentUnexpected('wallet error'),
      ),
    );

    await cubit.load();

    expect(cubit.state.error, isNotNull);
    expect(cubit.state.isLoading, false);
  });

  test('load() subscribes to watchSpNotificationsUsecase', () async {
    await cubit.load();
    verify(() => watchUsecase.execute()).called(1);
  });

  test('a progress with no prior started still shows a moving bar', () async {
    // The header sync starts at launch, so a subscriber joining mid-run sees a
    // Progress first. Without an origin the bar rendered 0 for the whole run.
    when(() => watchUsecase.execute()).thenAnswer(
      (_) => Stream<SpNotification>.value(
        const SpHeaderProgress(
          phase: SpHeaderValidationPhase.initialSync,
          current: 850000,
          end: 900000,
        ),
      ),
    );

    await cubit.load();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.headerValidationFrom, 850000);
    expect(cubit.state.headerValidationProgress, greaterThan(0.0));
  });

  test('load() applies replayed header validation notification', () async {
    when(() => watchUsecase.execute()).thenAnswer(
      (_) => Stream<SpNotification>.value(
        const SpHeaderProgressCompleted(SpHeaderValidationPhase.replay),
      ),
    );

    await cubit.load();
    await Future<void>.delayed(Duration.zero);

    expect(cubit.state.headerValidationStatus, SpHeaderValidationStatus.valid);
    expect(cubit.state.headerValidationPhase, SpHeaderValidationPhase.replay);
  });

  test(
    'load() keeps notifications live when wallet data is partially broken',
    () async {
      final controller = StreamController<SpNotification>.broadcast();
      addTearDown(controller.close);
      when(() => loadUsecase.execute()).thenAnswer(
        (_) async => const Err<SpWalletData, SilentFailure>(
          SilentUnexpected('history decode failed'),
        ),
      );
      when(() => watchUsecase.execute()).thenAnswer((_) => controller.stream);

      await cubit.load();
      await Future<void>.delayed(Duration.zero);
      controller.add(
        const SpHeaderProgressCompleted(SpHeaderValidationPhase.initialSync),
      );
      await Future<void>.delayed(Duration.zero);

      expect(cubit.state.error, isA<SilentUnexpected>());
      expect(
        cubit.state.headerValidationStatus,
        SpHeaderValidationStatus.valid,
      );
      expect(
        cubit.state.headerValidationPhase,
        SpHeaderValidationPhase.initialSync,
      );
    },
  );

  test(
    'recreated cubit restores current progress without another scan start',
    () async {
      // Regression for: after first cubit closes (route leave), a second
      // cubit (route re-entry) must still receive notifications. The usecase
      // exposes a broadcast stream so both subscribe without depleting the
      // single-take Rust receiver.
      final controller = StreamController<SpNotification>.broadcast();
      addTearDown(controller.close);
      when(() => watchUsecase.execute()).thenAnswer((_) => controller.stream);

      // First cubit
      await cubit.load();
      final firstEvents = <SpNotification>[];
      final firstStateSub = cubit.stream.listen((s) {
        if (s.isScanning) {
          firstEvents.add(const SpScanStarted(1, 2));
        }
      });
      controller.add(const SpScanStarted(1, 2));
      await Future<void>.delayed(Duration.zero);
      expect(firstEvents, isNotEmpty);
      await firstStateSub.cancel();
      await cubit.close();

      final startedAt = DateTime(2026, 11, 30);
      when(() => watchUsecase.execute()).thenAnswer(
        (_) => Stream.multi((observer) {
          final live = controller.stream.listen(observer.add);
          observer.onCancel = live.cancel;
          // What the repository replays to a subscriber joining mid-scan.
          observer
            ..add(SpScanStarted(1, 25, startedAt: startedAt))
            ..add(const SpScanSpendProgress(15, 20, from: 10));
        }),
      );
      final cubit2 = buildCubit();
      addTearDown(cubit2.close);

      await cubit2.load();
      await Future<void>.delayed(Duration.zero);
      expect(cubit2.state.isScanning, true);
      expect(cubit2.state.scanPhase, SpScanPhase.spend);
      expect(cubit2.state.scanFrom, 10);
      expect(cubit2.state.scanCurrent, 15);
      expect(cubit2.state.scanTo, 20);
      expect(cubit2.state.scanStartTime, startedAt);
      expect(cubit2.state.scanProgress, closeTo(6 / 11, 0.001));
      verifyNever(() => scanUsecase.execute());
    },
  );

  test('a wallet read never decides whether a scan is running', () async {
    // The read can race the end of a scan; only notifications say it runs.
    when(() => loadUsecase.execute())
        .thenAnswer((_) async => Ok(buildData(isScanning: true)));

    await cubit.load();
    await pumpEventQueue();

    expect(cubit.state.isScanning, isFalse);
    expect(cubit.state.hasScanProgress, isFalse);
  });

  test('ScanSpWalletUsecase is never called during load()', () async {
    await cubit.load();
    verifyNever(() => scanUsecase.execute());
  });

  group('pullToRefresh', () {
    test('restamps the missing times before the reload', () async {
      final calls = <String>[];
      when(() => harness.restampUsecase.execute()).thenAnswer((_) {
        calls.add('restamp');
        return const Ok<void, SilentFailure>(null);
      });
      when(() => loadUsecase.execute()).thenAnswer((_) async {
        calls.add('load');
        return Ok<SpWalletData, SilentFailure>(buildData());
      });

      await cubit.pullToRefresh();

      expect(calls, ['restamp', 'load']);
      expect(cubit.state.spAddress, 'sp1qtest');
    });

    test('a failed restamp still reloads the wallet', () async {
      when(() => harness.restampUsecase.execute()).thenReturn(
        const Err<void, SilentFailure>(SilentUnexpected('lock poisoned')),
      );

      await cubit.pullToRefresh();

      verify(() => loadUsecase.execute()).called(1);
      expect(cubit.state.spAddress, 'sp1qtest');
      expect(cubit.state.error, isNull);
    });

    test('load() alone does not restamp', () async {
      await cubit.load();

      verifyNever(() => harness.restampUsecase.execute());
    });
  });

  group('generateTaprootAddress', () {
    test(
      'each call reveals a fresh address via the usecase and updates state',
      () async {
        var calls = 0;
        when(() => generateUsecase.execute()).thenAnswer((_) async {
          calls++;
          return Ok<String, SilentFailure>(
            calls == 1 ? 'bcrt1pfirst' : 'bcrt1psecond',
          );
        });

        await cubit.generateTaprootAddress();
        expect(cubit.state.taprootReceiveAddress, 'bcrt1pfirst');
        expect(cubit.state.isGeneratingAddress, false);

        await cubit.generateTaprootAddress();
        expect(cubit.state.taprootReceiveAddress, 'bcrt1psecond');
        expect(cubit.state.isGeneratingAddress, false);

        verify(() => generateUsecase.execute()).called(2);
      },
    );

    test('sets error and clears isGeneratingAddress on failure', () async {
      when(() => generateUsecase.execute()).thenAnswer(
        (_) async =>
            const Err<String, SilentFailure>(SilentUnexpected('derive failed')),
      );

      await cubit.generateTaprootAddress();

      expect(cubit.state.error, isNotNull);
      expect(cubit.state.isGeneratingAddress, false);
    });
  });

  group('revokeWallet', () {
    test('delegates to the revoke usecase', () async {
      when(() => revokeUsecase.execute())
          .thenAnswer((_) async => const Ok(null));

      final revoked = await cubit.revokeWallet();

      verify(() => revokeUsecase.execute()).called(1);
      expect(revoked, isTrue);
    });

    test(
      'returns false and surfaces the error when the usecase returns Err',
      () async {
        when(
          () => revokeUsecase.execute(),
        ).thenAnswer((_) async => const Err(SilentUnexpected('delete failed')));

        final revoked = await cubit.revokeWallet();

        expect(revoked, isFalse);
        expect(cubit.state.error, isA<SilentUnexpected>());
        expect(cubit.state.isRevoking, isFalse);
      },
    );
  });
}
