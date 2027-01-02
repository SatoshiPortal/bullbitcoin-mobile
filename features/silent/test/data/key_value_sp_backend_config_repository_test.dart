import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:silent/src/data/key_value_sp_backend_config_repository.dart';
import 'package:silent/src/domain/entities/sp_backend_config.dart';
import 'package:silent/src/domain/repositories/sp_backend_config_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secrets/testing.dart';
import 'package:primitives/primitives.dart';

import '../sp_fakes.dart';

void main() {
  group('wallet birthday', () {
    late FakeSecureStoragePlatform storage;
    late KeyValueSpBackendConfigRepository repository;

    SpBackendConfig config({String blindbitUrl = 'http://blindbit.example'}) =>
        SpBackendConfig(
          network: BitcoinNetwork.regtest,
          blindbitUrl: blindbitUrl,
          electrumUrl: 'tcp://electrum.example:50001',
        );

    Future<int?> birthday() async => (await repository.birthdayHeight()).fold(
      (height) => height,
      (failure) => fail('${failure.runtimeType}'),
    );

    Future<SpBackendConfig?> stored() async => (await repository.fetch()).fold(
      (value) => value,
      (failure) => fail('${failure.runtimeType}'),
    );

    setUp(() {
      storage = FakeSecureStoragePlatform();
      repository = KeyValueSpBackendConfigRepository(
        storage: spKeychain(storage),
      );
    });

    test('is unknown until one is recorded', () async {
      expect(await birthday(), isNull);
      await repository.save(config());
      expect(await birthday(), isNull);
    });

    test('only a lower block replaces a recorded one', () async {
      await repository.save(config());

      expect(await repository.recordBirthdayHeight(900000), isA<Ok>());
      expect(await birthday(), 900000);
      await repository.recordBirthdayHeight(950000);
      expect(await birthday(), 900000);
      await repository.recordBirthdayHeight(850000);
      expect(await birthday(), 850000);
    });

    test('recording it leaves the config equal to what was saved', () async {
      // Callers compare the stored config with their own copy to notice a
      // swapped setup: a first scan must not look like one.
      await repository.save(config());
      await repository.recordBirthdayHeight(900000);

      expect(await stored(), config());
    });

    test('a changed config keeps it', () async {
      await repository.save(config());
      await repository.recordBirthdayHeight(900000);

      await repository.save(config(blindbitUrl: 'http://blindbit.new'));

      expect((await stored())?.blindbitUrl, 'http://blindbit.new');
      expect(await birthday(), 900000);
    });

    test('is removed with the config', () async {
      await repository.save(config());
      await repository.recordBirthdayHeight(900000);

      await repository.delete();
      await repository.save(config());

      expect(await birthday(), isNull);
    });

    test('is not written when no config is stored', () async {
      expect(await repository.recordBirthdayHeight(900000), isA<Ok>());

      expect(storage.entries, isEmpty);
      expect(await birthday(), isNull);
    });

    test('a save and a record asked for together both land', () async {
      await repository.save(config());

      await Future.wait([
        repository.save(config(blindbitUrl: 'http://blindbit.new')),
        repository.recordBirthdayHeight(900000),
      ]);

      expect((await stored())?.blindbitUrl, 'http://blindbit.new');
      expect(await birthday(), 900000);
    });

    test('a locked store is a failure, never a guess', () async {
      final locked = KeyValueSpBackendConfigRepository(
        storage: spKeychain(
          FakeSecureStoragePlatform(locked: true, writesFail: true),
        ),
      );

      expect(await locked.birthdayHeight(), isA<Err>());
      expect(await locked.recordBirthdayHeight(900000), isA<Err>());
    });
  });

  group('KeyValueSpBackendConfigRepository storage boundary', () {
    KeyValueSpBackendConfigRepository build(
      FakeSecureStoragePlatform storage,
    ) => KeyValueSpBackendConfigRepository(storage: spKeychain(storage));

    SpBackendConfig config() => SpBackendConfig(
      network: BitcoinNetwork.regtest,
      blindbitUrl: 'http://blindbit.example',
      electrumUrl: 'tcp://electrum.example:50001',
    );

    test('fetch returns Err when the storage read throws', () async {
      final result = await build(
        FakeSecureStoragePlatform(locked: true, writesFail: true),
      ).fetch();

      final failure = (result as Err<SpBackendConfig?, SilentFailure>).failure;
      expect(failure, isA<SilentUnexpected>());
      expect(failure.logMessage, contains('SP backend config read failed'));
    });

    test('save returns Err when the storage write throws', () async {
      final result = await build(
        FakeSecureStoragePlatform(locked: true, writesFail: true),
      ).save(config());

      final failure = (result as Err<void, SilentFailure>).failure;
      expect(failure, isA<SilentUnexpected>());
      expect(failure.logMessage, contains('SP backend config save failed'));
    });

    test('delete returns Err when the storage delete throws', () async {
      final result = await build(
        FakeSecureStoragePlatform(locked: true, writesFail: true),
      ).delete();

      final failure = (result as Err<void, SilentFailure>).failure;
      expect(failure, isA<SilentUnexpected>());
      expect(failure.logMessage, contains('SP backend config delete failed'));
    });

    test('fetch reports corrupt stored json as SilentConfigInvalid', () async {
      final storage = FakeSecureStoragePlatform();
      storage.entries['sp_backend_config'] = 'not json';

      final result = await build(storage).fetch();

      final failure = (result as Err<SpBackendConfig?, SilentFailure>).failure;
      expect(failure, isA<SilentConfigInvalid>());
    });

    test('fetchOrNull folds a corrupt config to absent but keeps a read '
        'failure as Err', () async {
      // Setup overwrites a corrupt config, so it reads as absent. A keystore
      // that cannot be read is not the same as "no wallet".
      final storage = FakeSecureStoragePlatform();
      storage.entries['sp_backend_config'] = 'not json';

      expect(
        (await build(storage).fetchOrNull()
                as Ok<SpBackendConfig?, SilentFailure>)
            .value,
        isNull,
      );
      expect(
        await build(FakeSecureStoragePlatform(locked: true, writesFail: true))
            .fetchOrNull(),
        isA<Err<SpBackendConfig?, SilentFailure>>(),
      );
    });

    test(
      'a corrupt config keeps the backend URL out of logs and failures',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'sp-config-log-',
        );
        addTearDown(() async {
          await log.flush();
          log = Logger.replace(directory: Directory.current);
          await directory.delete(recursive: true);
        });
        log = Logger.replace(directory: directory);
        final storage = FakeSecureStoragePlatform();
        storage.entries['sp_backend_config'] =
            '{"blindbitUrl": https://secret-host.example';

        final result = await build(storage).fetch();

        final failure =
            (result as Err<SpBackendConfig?, SilentFailure>).failure;
        expect(failure, isA<SilentConfigInvalid>());
        expect(failure.logMessage, isNot(contains('secret-host')));
        final lines = await log.readLogs();
        expect(
          lines.where(
            (line) => line.contains('SP backend config parse failed'),
          ),
          isNotEmpty,
        );
        for (final line in lines) {
          expect(line, isNot(contains('secret-host')));
        }
      },
    );

    test('save then fetch round-trips the config', () async {
      final repo = build(FakeSecureStoragePlatform());

      expect(await repo.save(config()), isA<Ok<void, SilentFailure>>());
      final result = await repo.fetch();

      expect((result as Ok<SpBackendConfig?, SilentFailure>).value, config());
    });
  });
}
