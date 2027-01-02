import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../sp_fakes.dart';

void main() {
  late MockSpAccountRepository repository;
  late ScanSpWalletUsecase usecase;
  late FakeSpFeatureGateUsecase gate;
  late FakeSpBackendConfigRepository configs;

  setUp(() {
    repository = MockSpAccountRepository();
    gate = FakeSpFeatureGateUsecase();
    configs = FakeSpBackendConfigRepository();
    usecase = ScanSpWalletUsecase(
      getSpFeatureGateUsecase: gate,
      repository: repository,
      configRepository: configs,
    );
  });

  group('wallet birthday', () {
    void scanAnswers(Result<void, SilentFailure> result) => when(
      () => repository.startScan(
        startHeight: any(named: 'startHeight'),
        automatic: any(named: 'automatic'),
      ),
    ).thenAnswer((_) async => result);

    setUp(() async {
      scanAnswers(const Ok(null));
      await configs.save(spBackendConfig());
    });

    test('the first chosen start block becomes the birthday', () async {
      expect(await usecase.execute(startHeight: 900000), isA<Ok>());
      expect(configs.birthday, 900000);
    });

    test('only a lower start block moves it', () async {
      expect(await usecase.execute(startHeight: 900000), isA<Ok>());
      expect(await usecase.execute(startHeight: 950000), isA<Ok>());
      expect(configs.birthday, 900000);
      expect(await usecase.execute(startHeight: 850000), isA<Ok>());
      expect(configs.birthday, 850000);
    });

    test('a scan with no start block records nothing', () async {
      expect(await usecase.execute(), isA<Ok>());
      expect(await usecase.execute(automatic: (revision: 1)), isA<Ok>());
      expect(configs.birthday, isNull);
    });

    test('a scan that did not start records nothing', () async {
      scanAnswers(const Err(SilentUnexpected('refused')));
      expect(await usecase.execute(startHeight: 900000), isA<Err>());
      expect(configs.birthday, isNull);
    });

    test('the config itself is left as it was', () async {
      expect(await usecase.execute(startHeight: 900000), isA<Ok>());
      final stored = (await configs.fetch()).fold((c) => c, (_) => null);
      expect(stored, spBackendConfig());
    });

    test('a failed write or a missing config never fails the scan', () async {
      configs.birthdaySaveShouldFail = true;
      expect(await usecase.execute(startHeight: 900000), isA<Ok>());
      configs.birthdaySaveShouldFail = false;
      await configs.delete();
      expect(await usecase.execute(startHeight: 900000), isA<Ok>());
      expect(configs.birthday, isNull);
    });
  });

  test(
    'closed capability gate refuses a new scan without touching the account',
    () async {
      gate.allowed = false;
      final result = await usecase.execute();
      expect((result as Err).failure, isA<SilentUnsupportedNetwork>());
      verifyZeroInteractions(repository);
    },
  );

  group('ScanSpWalletUsecase', () {
    test('calls startScan exactly once on the repository', () async {
      when(
        () => repository.startScan(
          startHeight: any(named: 'startHeight'),
          automatic: any(named: 'automatic'),
        ),
      ).thenAnswer((_) async => const Ok<void, SilentFailure>(null));

      final result = await usecase.execute();

      expect(result, isA<Ok<void, SilentFailure>>());
      verify(
        () => repository.startScan(
          startHeight: any(named: 'startHeight'),
          automatic: any(named: 'automatic'),
        ),
      ).called(1);
    });

    test(
      'each execute() delegates to startScan (idempotent pass-through)',
      () async {
        when(
          () => repository.startScan(
            startHeight: any(named: 'startHeight'),
            automatic: any(named: 'automatic'),
          ),
        ).thenAnswer((_) async => const Ok<void, SilentFailure>(null));

        expect(await usecase.execute(), isA<Ok<void, SilentFailure>>());
        expect(await usecase.execute(), isA<Ok<void, SilentFailure>>());

        // Two calls => two delegations, one-to-one. The use case adds no
        // dedup/throttle of its own; it is a thin pass-through.
        verify(
          () => repository.startScan(
            startHeight: any(named: 'startHeight'),
            automatic: any(named: 'automatic'),
          ),
        ).called(2);
      },
    );

    test('rethrows the exact error thrown by startScan', () async {
      final scanError = StateError('scan backend offline');
      when(
        () => repository.startScan(
          startHeight: any(named: 'startHeight'),
          automatic: any(named: 'automatic'),
        ),
      ).thenAnswer((_) async => throw scanError);

      // The same instance must propagate unchanged (no wrapping/swallowing).
      await expectLater(usecase.execute(), throwsA(same(scanError)));

      verify(
        () => repository.startScan(
          startHeight: any(named: 'startHeight'),
          automatic: any(named: 'automatic'),
        ),
      ).called(1);
    });

    test('does not touch any repository method other than startScan', () async {
      when(
        () => repository.startScan(
          startHeight: any(named: 'startHeight'),
          automatic: any(named: 'automatic'),
        ),
      ).thenAnswer((_) async => const Ok<void, SilentFailure>(null));

      expect(await usecase.execute(), isA<Ok<void, SilentFailure>>());

      verify(
        () => repository.startScan(
          startHeight: any(named: 'startHeight'),
          automatic: any(named: 'automatic'),
        ),
      ).called(1);
      // The scan entry point must never stop a scan or tear down the session.
      verifyNever(() => repository.stopScan());
      verifyNever(() => repository.dispose());
      verifyNoMoreInteractions(repository);
    });

    test('forwards a chosen start height to startScan', () async {
      when(
        () => repository.startScan(
          startHeight: any(named: 'startHeight'),
          automatic: any(named: 'automatic'),
        ),
      ).thenAnswer((_) async => const Ok<void, SilentFailure>(null));

      expect(
        await usecase.execute(startHeight: 800000),
        isA<Ok<void, SilentFailure>>(),
      );

      verify(() => repository.startScan(startHeight: 800000, automatic: null))
          .called(1);
    });

    test('forwards an automatic admission untouched', () async {
      when(
        () => repository.startScan(
          startHeight: any(named: 'startHeight'),
          automatic: any(named: 'automatic'),
        ),
      ).thenAnswer((_) async => const Ok<void, SilentFailure>(null));

      expect(
        await usecase.execute(automatic: (revision: 7)),
        isA<Ok<void, SilentFailure>>(),
      );

      verify(
        () => repository.startScan(startHeight: null, automatic: (revision: 7)),
      ).called(1);
    });
  });
}
