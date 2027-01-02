import 'dart:async';

import 'package:silent/src/data/key_value_sp_auto_scan_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secrets/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/silent.dart';

import '../sp_fakes.dart';

const _storageKey = 'sp_auto_scan_enabled';

class _DelayedAutoScanRead extends FakeSecureStoragePlatform {
  final reading = Completer<void>();
  final release = Completer<void>();

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    if (key != _storageKey) return super.read(key: key, options: options);
    reading.complete();
    await release.future;
    return 'true';
  }
}

void main() {
  group('KeyValueSpAutoScanRepository', () {
    test('reads enabled before warmUp so no caller has to guess', () {
      final repo = KeyValueSpAutoScanRepository(
        storage: spKeychain(FakeSecureStoragePlatform()),
      );

      expect(repo.isEnabledNow, isTrue);
    });

    test('warmUp on an empty store leaves auto scan enabled', () async {
      final repo = KeyValueSpAutoScanRepository(
        storage: spKeychain(FakeSecureStoragePlatform()),
      );

      await repo.warmUp();

      expect(repo.isEnabledNow, isTrue);
    });

    test('warmUp reads a stored opt-out', () async {
      final storage = FakeSecureStoragePlatform();
      storage.entries[_storageKey] = 'false';

      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));
      await repo.warmUp();

      expect(repo.isEnabledNow, isFalse);
    });

    test('warmUp reads a stored opt-in', () async {
      final storage = FakeSecureStoragePlatform();
      storage.entries[_storageKey] = 'true';

      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));
      await repo.warmUp();

      expect(repo.isEnabledNow, isTrue);
    });

    // A screen opened before the stored choice was read shows the default;
    // the read has to correct it.
    test('warmUp announces a stored opt-out', () async {
      final storage = FakeSecureStoragePlatform();
      storage.entries[_storageKey] = 'false';
      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));
      final changes = <bool>[];
      final sub = repo.changes.listen(changes.add);

      await repo.warmUp();
      await pumpEventQueue();

      expect(changes, [false]);
      await sub.cancel();
    });

    test('every change is announced once, a repeat is not', () async {
      final repo = KeyValueSpAutoScanRepository(
        storage: spKeychain(FakeSecureStoragePlatform()),
      );
      final changes = <bool>[];
      final sub = repo.changes.listen(changes.add);

      await repo.save(isEnabled: true);
      await repo.save(isEnabled: false);
      await repo.save(isEnabled: false);
      await repo.save(isEnabled: true);
      await pumpEventQueue();

      expect(changes, [false, true]);
      await sub.cancel();
    });

    test('warmUp treats an empty stored value as no choice', () async {
      final storage = FakeSecureStoragePlatform();
      storage.entries[_storageKey] = '';

      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));
      await repo.warmUp();

      expect(repo.isEnabledNow, isTrue);
    });

    test('warmUp treats an unreadable stored value as disabled', () async {
      final storage = FakeSecureStoragePlatform();
      storage.entries[_storageKey] = 'maybe';

      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));
      await repo.warmUp();

      expect(repo.isEnabledNow, isFalse);
    });

    test('save writes the opt-out and applies it right away', () async {
      final storage = FakeSecureStoragePlatform();
      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));

      await repo.save(isEnabled: false);

      expect(repo.isEnabledNow, isFalse);
      expect(storage.entries[_storageKey], 'false');
    });

    test('a stale warm-up cannot undo a newer opt-out', () async {
      final storage = _DelayedAutoScanRead();
      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));
      final warmUp = repo.warmUp();
      await storage.reading.future;

      expect(await repo.save(isEnabled: false), isA<Ok<void, SilentFailure>>());
      storage.release.complete();
      expect(await warmUp, isA<Ok<void, SilentFailure>>());

      expect(repo.isEnabledNow, isFalse);
      expect(storage.entries[_storageKey], 'false');
    });

    test('a failed opt-out write is still effective in this session', () async {
      final storage = FakeSecureStoragePlatform(
        entries: {_storageKey: 'true'},
        writesFail: true,
      );
      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));

      expect(
        await repo.save(isEnabled: false),
        isA<Err<void, SilentFailure>>(),
      );
      expect(await repo.warmUp(), isA<Ok<void, SilentFailure>>());

      expect(repo.isEnabledNow, isFalse);
      expect(storage.entries[_storageKey], 'true');
      storage.writesFail = false;
      expect(await repo.save(isEnabled: true), isA<Ok<void, SilentFailure>>());
      expect(repo.isEnabledNow, isTrue);
    });

    test('save writes the opt-in and applies it right away', () async {
      final storage = FakeSecureStoragePlatform();
      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));
      await repo.save(isEnabled: false);

      await repo.save(isEnabled: true);

      expect(repo.isEnabledNow, isTrue);
      expect(storage.entries[_storageKey], 'true');
    });

    test('a saved choice survives into a fresh repository', () async {
      final storage = FakeSecureStoragePlatform();
      await KeyValueSpAutoScanRepository(storage: spKeychain(storage))
          .save(isEnabled: false);

      final reopened = KeyValueSpAutoScanRepository(
        storage: spKeychain(storage),
      );
      await reopened.warmUp();

      expect(reopened.isEnabledNow, isFalse);
    });

    test('warmUp propagates a locked keystore', () async {
      final repo = KeyValueSpAutoScanRepository(
        storage: spKeychain(
          FakeSecureStoragePlatform(locked: true, writesFail: true),
        ),
      );

      expect(await repo.warmUp(), isA<Err<void, SilentFailure>>());
    });

    test('warmUp reads the saved choice once the keystore unlocks', () async {
      // The first tick after a cold start can run before the device is
      // unlocked. The read fails, the optimistic default stands, and the next
      // tick picks the stored opt-out up instead of keeping "enabled".
      final storage = FakeSecureStoragePlatform(
        entries: {_storageKey: 'false'},
        locked: true,
      );
      final repo = KeyValueSpAutoScanRepository(storage: spKeychain(storage));

      expect(await repo.warmUp(), isA<Err<void, SilentFailure>>());
      expect(repo.isEnabledNow, isTrue);

      storage.locked = false;
      expect(await repo.warmUp(), isA<Ok<void, SilentFailure>>());
      expect(repo.isEnabledNow, isFalse);
    });

    test(
      'save propagates a locked keystore after applying the choice',
      () async {
        final repo = KeyValueSpAutoScanRepository(
          storage: spKeychain(
            FakeSecureStoragePlatform(locked: true, writesFail: true),
          ),
        );

        expect(
          await repo.save(isEnabled: false),
          isA<Err<void, SilentFailure>>(),
        );
        expect(repo.isEnabledNow, isFalse);
      },
    );
  });
}
