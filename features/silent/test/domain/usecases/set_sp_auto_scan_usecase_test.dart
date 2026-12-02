import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/set_sp_auto_scan_usecase.dart';
import 'package:silent/src/domain/usecases/sync_sp_wallet_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../sp_fakes.dart';

class _MockSyncSpWalletUsecase extends Mock implements SyncSpWalletUsecase {}

void main() {
  late FakeSpAutoScanRepository repo;
  late SetSpAutoScanUsecase setUsecase;
  late GetSpAutoScanUsecase getUsecase;

  setUp(() {
    repo = FakeSpAutoScanRepository();
    setUsecase = SetSpAutoScanUsecase(repository: repo);
    getUsecase = GetSpAutoScanUsecase(repository: repo);
  });

  test('automatic scanning is on until the user says otherwise', () {
    expect(getUsecase.execute(), isTrue);
  });

  test('turning it off applies at once and persists', () async {
    await setUsecase.execute(isEnabled: false);

    expect(getUsecase.execute(), isFalse);
    expect(repo.stored, isFalse);
  });

  test('turning it back on persists too', () async {
    await setUsecase.execute(isEnabled: false);

    await setUsecase.execute(isEnabled: true);

    expect(getUsecase.execute(), isTrue);
    expect(repo.stored, isTrue);
  });

  test('warm up restores a stored off choice', () async {
    repo.stored = false;

    await repo.warmUp();

    expect(getUsecase.execute(), isFalse);
  });

  test('warm up with nothing stored leaves it on', () async {
    await setUsecase.execute(isEnabled: false);
    repo.stored = null;

    await repo.warmUp();

    expect(getUsecase.execute(), isTrue);
  });

  group('the scan starts with the setting', () {
    late _MockSyncSpWalletUsecase sync;

    setUp(() {
      sync = _MockSyncSpWalletUsecase();
      when(() => sync.execute()).thenAnswer((_) async => const Ok(null));
      setUsecase = SetSpAutoScanUsecase(repository: repo, sync: sync);
    });

    test('turning it on runs a sync right away', () async {
      await setUsecase.execute(isEnabled: false);

      await setUsecase.execute(isEnabled: true);

      verify(() => sync.execute()).called(1);
    });

    test('turning it off runs none', () async {
      await setUsecase.execute(isEnabled: false);

      verifyNever(() => sync.execute());
    });

    test('a failed sync does not fail the setting', () async {
      when(() => sync.execute())
          .thenAnswer((_) async => const Err(SilentScanBusy('busy')));

      final result = await setUsecase.execute(isEnabled: true);

      expect(result, isA<Ok<void, SilentFailure>>());
      expect(getUsecase.execute(), isTrue);
    });
  });
}
