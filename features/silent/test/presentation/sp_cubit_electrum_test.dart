import 'dart:async';

import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../sp_cubit_harness.dart';

import 'package:silent/src/domain/entities/sp_wallet_data.dart';

void main() {
  late SpCubitHarness harness;
  late MockLoadSpWalletDataUsecase loadUsecase;
  late MockWatchSpNotificationsUsecase watchUsecase;
  late MockScanSpWalletUsecase scanUsecase;
  late SpCubit cubit;
  late StreamController<SpNotification> notifController;

  final fakeBalance = SilentBalance(
    confirmedSat: Sats.fromInt(3000),
    totalUnifiedSat: Sats.fromInt(3000),
    spendableSat: Sats.fromInt(3000),
  );

  SpWalletData buildData() => SpWalletData(
    wallet: SilentWallet(
      spAddress: 'sp1qtest',
      balance: fakeBalance,
      isScanning: false,
      lastScannedHeight: null,
    ),
    history: <SpPayment>[],
    coins: const [],
    network: BitcoinNetwork.regtest,
  );

  setUp(() {
    harness = SpCubitHarness();
    loadUsecase = harness.loadUsecase;
    watchUsecase = harness.watchUsecase;
    scanUsecase = harness.scanUsecase;
    notifController = StreamController<SpNotification>.broadcast();

    when(() => loadUsecase.execute())
        .thenAnswer((_) async => Ok<SpWalletData, SilentFailure>(buildData()));
    when(() => watchUsecase.execute())
        .thenAnswer((_) => notifController.stream);

    cubit = harness.build();
  });

  tearDown(() async {
    await cubit.close();
    await notifController.close();
  });

  test('ElectrumTx notification triggers wallet data reload', () async {
    await cubit.load();
    clearInteractions(loadUsecase);

    notifController.add(
      SpElectrumTx(
        kind: SpCoinSource.segwit,
        txid: 'aabbcc',
        amountSat: Sats.fromInt(1000),
      ),
    );
    await Future.delayed(Duration.zero);

    verify(() => loadUsecase.execute()).called(greaterThanOrEqualTo(1));
  });

  test(
    'ElectrumTx notification does NOT invoke ScanSpWalletUsecase.execute',
    () async {
      await cubit.load();

      notifController.add(
        SpElectrumTx(
          kind: SpCoinSource.segwit,
          txid: 'aabbcc',
          amountSat: Sats.fromInt(1000),
        ),
      );
      await Future.delayed(Duration.zero);

      verifyNever(() => scanUsecase.execute());
    },
  );

  test('NewOutput notification triggers data reload without scan', () async {
    await cubit.load();
    clearInteractions(loadUsecase);

    notifController.add(SpNewOutput('abc:0', Sats.zero));
    await Future.delayed(Duration.zero);

    verify(() => loadUsecase.execute()).called(greaterThanOrEqualTo(1));
    verifyNever(() => scanUsecase.execute());
  });

  test('OutputSpent notification triggers data reload without scan', () async {
    await cubit.load();
    clearInteractions(loadUsecase);

    notifController.add(const SpOutputSpent('abc:0'));
    await Future.delayed(Duration.zero);

    verify(() => loadUsecase.execute()).called(greaterThanOrEqualTo(1));
    verifyNever(() => scanUsecase.execute());
  });

  test('reorg refreshes wallet data even during a scan', () async {
    await cubit.load();
    notifController.add(const SpScanStarted(100, 200));
    await Future.delayed(Duration.zero);
    clearInteractions(loadUsecase);

    notifController.add(const SpReorg(150));
    await Future.delayed(Duration.zero);

    verify(() => loadUsecase.execute()).called(greaterThanOrEqualTo(1));
    verifyNever(() => scanUsecase.execute());
  });

  test('a refused server report reloads the wallet data', () async {
    // The payment and the coin it names now read as failed.
    await cubit.load();
    notifController.add(const SpScanStarted(100, 200));
    await Future.delayed(Duration.zero);
    clearInteractions(loadUsecase);

    notifController.add(
      const SpValidationFailed(SpValidationFailureKind.spOutput, 'abc:0'),
    );
    await Future.delayed(Duration.zero);

    verify(() => loadUsecase.execute()).called(greaterThanOrEqualTo(1));
    verifyNever(() => scanUsecase.execute());
  });

  test('checkpoint mismatch marks the chain as invalid', () async {
    await cubit.load();
    notifController.add(
      const SpHeaderProgressCompleted(SpHeaderValidationPhase.initialSync),
    );
    await Future.delayed(Duration.zero);
    expect(cubit.state.headerValidationStatus, SpHeaderValidationStatus.valid);

    notifController.add(const SpHeaderCheckpointMismatch());
    await Future.delayed(Duration.zero);

    expect(
      cubit.state.headerValidationStatus,
      SpHeaderValidationStatus.invalidChain,
    );
    verifyNever(() => scanUsecase.execute());
  });
}
