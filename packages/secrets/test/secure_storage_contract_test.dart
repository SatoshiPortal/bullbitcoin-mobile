import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/src/data/data.dart';
import 'package:secrets/src/data/models/secret_model.dart';
import 'package:secrets/testing.dart';

import 'result_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final id = Fingerprint('01020304');
  const seedKey = 'seed_01020304';
  const dekKey = 'com.bullbitcoin.secrets/dek/swaps/main';
  late FakeSecureStoragePlatform storage;
  late FlutterSecureStorageDatasource source;
  late DatabaseKeyRepository keys;
  late OwnerKeychain owners;

  setUp(() {
    storage = FakeSecureStoragePlatform().install();
    source = FlutterSecureStorageDatasource();
    keys = DatabaseKeyRepository();
    owners = OwnerKeychain();
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test(
    'seed, DEK, PIN and owner calls share the existing Android layout',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final seed = BytesSecretModel(bytes: List.filled(16, 0));
      await source.storeSecret(
        id: id,
        secret: seed,
        seedOf: (_) async => Uint8List(16),
      );
      expect(await source.fetchSecretForLookup(id), isA<BytesSecretModel>());
      await source.trashSecret(id);

      ok(await keys.forModule(module: 'swaps', name: 'main'));
      ok(await keys.existing(module: 'swaps', name: 'main'));
      ok(await keys.reset(module: 'swaps', name: 'main'));

      for (final key in [OwnerKey.pin, OwnerKey.spAutoScan]) {
        ok(await owners.write(key, 'synthetic'));
        expect(ok(await owners.read(key)), 'synthetic');
        ok(await owners.delete(key));
      }
      for (final key in [
        seedKey,
        dekKey,
        'securityKey',
        'sp_auto_scan_enabled',
      ]) {
        final calls = storage.platformCalls.where((call) => call.key == key);
        expect(calls.map((call) => call.operation).toSet(), {
          'read',
          'write',
          'delete',
        });
        for (final call in calls) {
          expect(call.options, containsPair('resetOnError', 'false'));
          expect(
            call.options,
            containsPair('migrateOnAlgorithmChange', 'false'),
          );
          expect(call.options, containsPair('storageNamespace', ''));
          expect(call.options, containsPair('preferencesKeyPrefix', ''));
          expect(
            call.options,
            containsPair(
              'keyCipherAlgorithm',
              'RSA_ECB_OAEPwithSHA_256andMGF1Padding',
            ),
          );
          expect(
            call.options,
            containsPair('storageCipherAlgorithm', 'AES_GCM_NoPadding'),
          );
        }
      }
    },
  );

  test(
    'locked iOS reads are not absent seeds, DEKs or owner entries',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      storage.locked = true;
      await expectLater(
        source.fetchSecretForLookup(id),
        throwsA(isA<KeystoreLockedException>()),
      );
      expect(
        err(await keys.existing(module: 'swaps', name: 'main')),
        isA<KeystoreLockedFailure>(),
      );
      for (final key in [OwnerKey.pin, OwnerKey.spAutoScan]) {
        expect(err(await owners.read(key)), isA<KeystoreLockedFailure>());
      }
      for (final call in storage.platformCalls) {
        expect(
          call.options,
          containsPair('accessibility', 'first_unlock_this_device'),
        );
      }

      storage.locked = false;
      expect(await source.fetchSecretForLookup(id), isNull);
      expect(
        err(await keys.existing(module: 'swaps', name: 'main')),
        isA<SecretNotFoundFailure>(),
      );
      for (final key in [OwnerKey.pin, OwnerKey.spAutoScan]) {
        expect(ok(await owners.read(key)), isNull);
      }
      expect(
        storage.platformCalls.every((call) => call.operation == 'read'),
        isTrue,
      );
    },
  );

  test('an unreadable seed is not a clean miss', () async {
    expect(await source.fetchSecretForLookup(id), isNull);
    storage.entries[seedKey] = 'invalid envelope';
    await expectLater(source.fetchSecretForLookup(id), throwsFormatException);
    expect(storage.entries[seedKey], 'invalid envelope');
    expect(
      storage.platformCalls.every((call) => call.operation == 'read'),
      isTrue,
    );
  });

  test('a failed DEK read never generates or writes a replacement', () async {
    storage.entries[dekKey] = 'occupied';
    final error = PlatformException(code: 'read failed');
    storage.scripted.addAll([error, error]);
    var generated = 0;
    await expectLater(
      source.fetchOrCreateModuleKey(
        kind: KeyKind.dek,
        package: 'swaps',
        name: 'main',
        generateHex: () {
          generated++;
          return List.filled(64, '0').join();
        },
      ),
      throwsA(same(error)),
    );
    expect(storage.entries[dekKey], 'occupied');
    expect(generated, 0);
    expect(storage.platformCalls.map((call) => call.operation), [
      'read',
      'read',
    ]);
  });
}
