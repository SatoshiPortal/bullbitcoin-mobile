import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/set_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/stop_sp_scan_usecase.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../sp_fakes.dart';

void main() {
  late FakeSpAutoScanRepository repo;
  late FakeSpAccountRepository account;
  late FakeSpFeatureGateUsecase gate;
  late SetSpAutoScanUsecase setUsecase;
  late GetSpAutoScanUsecase getUsecase;

  setUp(() {
    repo = FakeSpAutoScanRepository();
    account = FakeSpAccountRepository();
    gate = FakeSpFeatureGateUsecase();
    setUsecase = SetSpAutoScanUsecase(
      repository: repo,
      scanSpWalletUsecase: ScanSpWalletUsecase(
        getSpFeatureGateUsecase: gate,
        repository: account,
      ),
      stopSpScanUsecase: StopSpScanUsecase(repository: account),
    );
    getUsecase = GetSpAutoScanUsecase(repository: repo);
  });

  test('scanning is on until the user says otherwise', () {
    expect(getUsecase.execute(), isTrue);
  });

  group('turning scanning off', () {
    test('applies at once and persists', () async {
      await setUsecase.execute(isEnabled: false);

      expect(getUsecase.execute(), isFalse);
      expect(repo.stored, isFalse);
    });

    test('stops the scanner and starts nothing', () async {
      final result = await setUsecase.execute(isEnabled: false);

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(account.stopScanCount, 1);
      expect(account.startScanCount, 0);
    });

    // The choice holds for the session even when the keystore refuses it, so a
    // scanner must not keep running behind a switch that reads off.
    test('stops the scanner even when the choice cannot be saved', () async {
      repo.saveShouldFail = true;

      final result = await setUsecase.execute(isEnabled: false);

      expect(result, isA<Err<void, SilentFailure>>());
      expect(getUsecase.execute(), isFalse);
      expect(account.stopScanCount, 1);
    });
  });

  group('turning scanning on', () {
    setUp(() async {
      await setUsecase.execute(isEnabled: false);
      account.stopScanCount = 0;
    });

    test('persists', () async {
      await setUsecase.execute(isEnabled: true);

      expect(getUsecase.execute(), isTrue);
      expect(repo.stored, isTrue);
    });

    // The user asking is the go-ahead the month rule waits for, so this start
    // carries no admission for the repository to refuse.
    test('starts the scanner now, as the user asking', () async {
      final result = await setUsecase.execute(isEnabled: true);

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(account.startScanCount, 1);
      expect(account.lastScanWasAutomatic, isFalse);
      expect(account.lastScanMaxBlocks, isNull);
      expect(account.lastScanStartHeight, isNull);
    });

    test('starts from the height the user chose', () async {
      await setUsecase.execute(isEnabled: true, startHeight: 800000);

      expect(account.lastScanStartHeight, 800000);
    });

    // A sync tick that lands while the scanner is being started must find
    // scanning still off, and leave it alone. Had the switch read on first,
    // that tick would judge the wallet before the start is on record.
    test('starts the scanner before the switch reads on', () async {
      bool? readOnAtStart;
      account.beforeScanOnce = () => readOnAtStart = getUsecase.execute();

      await setUsecase.execute(isEnabled: true);

      expect(readOnAtStart, isFalse);
      expect(getUsecase.execute(), isTrue);
    });

    test('a start that fails leaves scanning off', () async {
      gate.allowed = false;

      final result = await setUsecase.execute(isEnabled: true);

      expect(result, isA<Err<void, SilentFailure>>());
      expect(account.startScanCount, 0);
      expect(getUsecase.execute(), isFalse);
      expect(repo.stored, isFalse);
    });

    // An on that was not saved reads off again as soon as the stored choice is
    // read back, which every sync tick does.
    test('an on that cannot be saved stops the scanner again', () async {
      repo.saveShouldFail = true;

      final result = await setUsecase.execute(isEnabled: true);

      expect(result, isA<Err<void, SilentFailure>>());
      expect(account.startScanCount, 1);
      expect(account.stopScanCount, 1);
      expect(getUsecase.execute(), isFalse);
    });
  });

  test('every change is announced, once', () async {
    final changes = <bool>[];
    final sub = getUsecase.watch().listen(changes.add);

    await setUsecase.execute(isEnabled: false);
    await setUsecase.execute(isEnabled: false);
    await setUsecase.execute(isEnabled: true);
    await pumpEventQueue();

    expect(changes, [false, true]);
    await sub.cancel();
  });

  test('warm up restores a stored off choice', () async {
    repo.stored = false;

    await repo.warmUp();

    expect(getUsecase.execute(), isFalse);
  });

  test('warm up with nothing stored leaves it on', () async {
    await repo.warmUp();

    expect(getUsecase.execute(), isTrue);
  });

  // The stored value may be stale, or the write may have failed: an off the
  // user chose in this session is not undone by reading it back.
  test('warm up does not undo an off chosen in this session', () async {
    await setUsecase.execute(isEnabled: false);
    repo.stored = null;

    await repo.warmUp();

    expect(getUsecase.execute(), isFalse);
  });
}
