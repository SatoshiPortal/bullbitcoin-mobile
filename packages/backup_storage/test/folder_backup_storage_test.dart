import 'dart:async';

import 'package:backup_storage/backup_storage.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'support/storage_contract.dart' show ok, storageContract;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');
  const mimeType = 'application/vnd.bull.metadata+json';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late _Store store;
  late _FolderPlatform platform;
  late FolderBackupStorage storage;
  final bytes = Uint8List.fromList([0, 255, 13, 10]);

  setUp(() {
    store = _Store();
    platform = _FolderPlatform();
    storage = FolderBackupStorage(store);
    messenger.setMockMethodCallHandler(channel, platform.invoke);
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// The user picks and confirms: the configured grant is then used as a
  /// later run would, without asking again.
  Future<StorageSession> select({String scope = ''}) async {
    final picked = ok(await storage.authorize(interactive: true, scope: scope));
    picked.dispose();
    ok(
      await storage.commitAuthorization(
        scope: scope,
        pick: picked.account.pendingPick ?? '',
      ),
    );
    // The caller recorded the choice: the old grant is no longer needed.
    ok(
      await storage.reconcileAuthorization(
        scope: scope,
        selectedAccount: picked.account.id,
      ),
    );
    return ok(await storage.authorize(interactive: false, scope: scope));
  }

  group('Folder contract', () {
    setUp(() async {
      (await select()).dispose();
    });

    storageContract(() => storage, matchByExtension: true);
  });

  test('discovery asks for read access rather than write access', () async {
    platform.readOnly = true;
    final discovery = ok(await storage.authorizeForDiscovery());
    await discovery.close();
    expect(await store.read(), isNull);
    expect(await storage.authorize(interactive: true), isA<Err>());
  });

  test(
    'native mutations receive the remaining Dart operation budget',
    () async {
      final session = await select();
      final object = ok(
        await session.create(
          name: 'backup.bullmeta',
          mimeType: mimeType,
          bytes: bytes,
        ),
      );
      ok(await session.delete(object));
      expect(platform.mutationTimeouts, [
        inInclusiveRange(1, 29500),
        inInclusiveRange(1, 29500),
      ]);
    },
  );

  test(
    'renewing a stale bookmark retains receipts and the configured account',
    () async {
      final session = await select();
      final object = ok(
        await session.create(
          name: 'backup.bullmeta',
          mimeType: mimeType,
          bytes: bytes,
        ),
      );
      platform.staleBookmark = true;
      expect(ok(await session.read(object, maxBytes: bytes.length)), bytes);
      expect(await store.read(), contains('"token":"renewed"'));
      final restarted = FolderBackupStorage(store);
      final reopened = ok(await restarted.authorize(interactive: false));
      expect(reopened.account.id, session.account.id);
      expect(
        ok(await reopened.list(mimeType: mimeType)).single.durability,
        Durability.durable,
      );
    },
  );

  test(
    'a failed bookmark replacement leaves the existing grant intact',
    () async {
      final session = await select();
      final before = await store.read();
      platform.staleBookmark = true;
      store.rejectWrites = true;
      expect(
        await session.list(mimeType: mimeType),
        isA<Err<List<StoredObject>, BackupStorageFailure>>().having(
          (error) => error.failure,
          'failure',
          isA<BackupStoragePermissionRevokedFailure>(),
        ),
      );
      expect(await store.read(), before);
    },
  );

  for (final (count, size, allowedReads) in [
    (33, 4, 32),
    (5, 4 * 1024 * 1024, 4),
    (6, 3 * 1024 * 1024, 6),
  ]) {
    test('configured listing bounds receipt reads ($count × $size)', () async {
      final session = await select();
      final content = Uint8List(size);
      for (var i = 0; i < count; i++) {
        ok(
          await session.create(
            name: '$i.bullmeta',
            mimeType: mimeType,
            bytes: content,
          ),
        );
      }
      platform.calls.clear();
      expect(
        await session.list(mimeType: mimeType),
        isA<Err<List<StoredObject>, BackupStorageFailure>>().having(
          (error) => error.failure,
          'failure',
          isA<BackupStorageUnavailableFailure>(),
        ),
      );
      expect(
        platform.calls.where((call) => call == 'read'),
        hasLength(allowedReads),
      );
      if (count == 6) expect(platform.readLimits.last, 1024 * 1024);
    });
  }

  test(
    'a vault selection persists only after verified write and adoption',
    () async {
      final folder = ok(await storage.selectVaultFolder(writable: true));
      expect(platform.grants, isEmpty);
      expect(
        await storage.stageVaultFolder(folder, scope: 'wallet'),
        isA<Err<StorageSession, BackupStorageFailure>>(),
      );
      expect(platform.calls, ['pickVaultFolder']);
      const name = '2026-12-13_example_encrypted_vault.json';
      ok(await folder.writeVault(name: name, bytes: bytes));
      expect(platform.grants, isEmpty);
      final object = ok(await folder.listVaults()).objects.single;
      expect(ok(await folder.read(object, maxBytes: bytes.length)), bytes);
      final pending = ok(
        await storage.stageVaultFolder(folder, scope: 'wallet'),
      );
      final pick = pending.account.pendingPick;
      expect(pick, isNotNull);
      ok(await storage.commitAuthorization(scope: 'wallet', pick: pick ?? ''));
      ok(
        await storage.reconcileAuthorization(
          scope: 'wallet',
          selectedAccount: pending.account.id,
        ),
      );
      final next = ok(await storage.selectVaultFolder(writable: false));
      expect(identical(folder, next), isFalse);
      await next.close();
      expect(
        await next.listVaults(),
        isA<Err<StorageListing, BackupStorageFailure>>(),
      );
      await folder.close();
      expect(platform.grants, {'first'});
      expect(
        platform.calls.where((call) => call == 'persistSelection'),
        hasLength(1),
      );
      expect(platform.calls, isNot(contains('release')));
      ok(await storage.authorize(interactive: false, scope: 'wallet'))
          .dispose();
    },
  );

  group('promotion of a folder read for recovery', () {
    const name = '2026-12-13_example_encrypted_vault.json';

    Future<void> seed() async {
      final writer = ok(await storage.selectVaultFolder(writable: true));
      ok(await writer.writeVault(name: name, bytes: bytes));
      await writer.close();
    }

    Future<void> readVault(FolderSelection folder) async {
      final object = ok(await folder.listVaults()).objects.single;
      ok(await folder.read(object, maxBytes: bytes.length));
    }

    FolderPromotionRefusal? refusal(
      Result<void, BackupStorageFailure> result,
    ) => switch (result) {
      Err(failure: BackupStoragePromotionRefusedFailure(:final reason)) =>
        reason,
      _ => null,
    };

    test('a writable selection promotes after reading a vault', () async {
      await seed();
      final folder = ok(await storage.selectVaultFolder(writable: true));
      expect(folder.hasVerifiedVaultWrite, isFalse);
      await readVault(folder);
      expect(folder.hasVerifiedVaultWrite, isFalse);

      ok(storage.promoteAfterVerifiedRead(folder));

      expect(folder.hasVerifiedVaultWrite, isTrue);
      ok(await storage.stageVaultFolder(folder, scope: 'wallet'));
    });

    test(
      'a bookmark returned at promotion survives closing the lease',
      () async {
        await seed();
        platform.bookmarkOnPersist = 'durable-bookmark';
        final folder = ok(await storage.selectVaultFolder(writable: true));
        await readVault(folder);
        expect(await store.read(), isNull);
        expect(platform.grants, isEmpty);
        ok(storage.promoteAfterVerifiedRead(folder));
        final pending = ok(
          await storage.stageVaultFolder(folder, scope: 'wallet'),
        );
        expect(await store.read(), contains('durable-bookmark'));
        ok(
          await storage.commitAuthorization(
            scope: 'wallet',
            pick: pending.account.pendingPick ?? '',
          ),
        );
        await folder.close();
        final restarted = FolderBackupStorage(store);
        final configured = ok(
          await restarted.authorize(interactive: false, scope: 'wallet'),
        );
        expect(configured.account.id, pending.account.id);
        expect(platform.grants, {'durable-bookmark'});
      },
    );

    test('a read-only selection is refused', () async {
      await seed();
      final folder = ok(await storage.selectVaultFolder(writable: false));
      await readVault(folder);
      expect(
        refusal(storage.promoteAfterVerifiedRead(folder)),
        FolderPromotionRefusal.notWritable,
      );
      expect(folder.hasVerifiedVaultWrite, isFalse);
    });

    test('a selection that read nothing is refused', () async {
      await seed();
      final folder = ok(await storage.selectVaultFolder(writable: true));
      ok(await folder.listVaults());
      expect(
        refusal(storage.promoteAfterVerifiedRead(folder)),
        FolderPromotionRefusal.readNotVerified,
      );
      expect(folder.hasVerifiedVaultWrite, isFalse);
    });

    test('another storage or a closed selection is refused', () async {
      await seed();
      final folder = ok(await storage.selectVaultFolder(writable: true));
      await readVault(folder);
      expect(
        refusal(FolderBackupStorage(_Store()).promoteAfterVerifiedRead(folder)),
        FolderPromotionRefusal.differentSelection,
      );
      await folder.close();
      expect(
        refusal(storage.promoteAfterVerifiedRead(folder)),
        FolderPromotionRefusal.differentSelection,
      );
      expect(folder.hasVerifiedVaultWrite, isFalse);
    });
  });

  Future<StoredObject> create(StorageSession session) async => ok(
    await session.create(
      name: 'bull-data-one.bullmeta',
      mimeType: mimeType,
      bytes: bytes,
    ),
  );

  test(
    'a native folder result after timeout closes only its own selection',
    () async {
      (await select()).dispose();
      platform.calls.clear();
      final delayed = Completer<void>();
      platform.pickGate = delayed;
      final expirations = <void Function()>[];
      await runZoned(
        () async {
          final result = storage.selectVaultFolder(writable: true);
          await Future<void>.delayed(Duration.zero);
          expect(platform.calls, ['pickVaultFolder']);
          expirations.single();
          expect(
            _failure(await result),
            isA<BackupStorageUnavailableFailure>(),
          );
          delayed.complete();
          await Future<void>.delayed(Duration.zero);
          expect(platform.calls, ['pickVaultFolder', 'closeSelection']);
          expect(platform.grants, {'first'});
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (_, parent, zone, duration, callback) {
            final timer = parent.createTimer(zone, duration, callback);
            if (duration == const Duration(minutes: 2)) {
              expirations.add(() {
                timer.cancel();
                zone.run(callback);
              });
            }
            return timer;
          },
        ),
      );
    },
  );

  test(
    'noninteractive authorization stays headless, including after restart',
    () async {
      expect(
        _failure(await storage.authorize(interactive: false)),
        isA<BackupStorageAuthorizationRequiredFailure>(),
      );
      expect(platform.calls, isEmpty);
      final first = await select();
      first.dispose();

      final restarted = FolderBackupStorage(store);
      final background = ok(await restarted.authorize(interactive: false));
      expect(background.account.id, first.account.id);
      expect(platform.calls, ['pick', 'inspect', 'inspect', 'inspect']);
    },
  );

  test(
    'bounded listing counts unrelated entries and never reads receipts',
    () async {
      final session = await select();
      final object = await create(session);
      platform.files['unrelated.json'] = bytes;
      platform.files['later.bullmeta'] = bytes;
      platform.calls.clear();
      final page = ok(
        await session.listBounded(mimeType: mimeType, maxObjects: 2),
      );
      expect(page.truncated, isTrue);
      expect(page.objects.single.id, object.id);
      expect(page.objects.single.durability, Durability.pending);
      expect(platform.calls, ['listBounded']);
    },
  );

  test(
    'a listing still loading is incomplete and never an empty folder',
    () async {
      final session = await select();
      await create(session);
      platform.files['second.json'] = bytes;
      platform.loadingListings = 2;
      final loading = ok(
        await session.listBounded(mimeType: mimeType, maxObjects: 10),
      );
      expect(loading.truncated, isTrue);
      expect(
        _failure(await session.list(mimeType: mimeType)),
        isA<BackupStorageUnavailableFailure>(),
      );
      final complete = ok(
        await session.listBounded(mimeType: mimeType, maxObjects: 10),
      );
      expect(complete.truncated, isFalse);
    },
  );

  test(
    'round trip verifies bytes, applies literal prefix and filters extension',
    () async {
      final session = await select();
      platform.calls.clear();
      final object = await create(session);
      expect(object.durability, Durability.durable);
      expect(platform.calls, ['create', 'read']);
      expect(ok(await session.read(object, maxBytes: bytes.length)), bytes);
      expect(
        _failure(await session.read(object, maxBytes: bytes.length - 1)),
        isA<BackupStorageTooLargeFailure>(),
      );
      platform.files['bull-data-unrelated.json'] = bytes;
      platform.files['foreign.bullmeta'] = bytes;
      final listed = ok(
        await session.list(mimeType: 'ignored', namePrefix: 'bull-data-'),
      );
      expect(listed.map((item) => item.id), [object.id]);
      expect(listed.single.durability, Durability.durable);
      expect(
        ok(await session.list(mimeType: mimeType, namePrefix: 'bull-data.*')),
        isEmpty,
      );
      ok(await session.delete(object));
      expect(
        ok(await session.list(mimeType: mimeType, namePrefix: 'bull-data-')),
        isEmpty,
      );
      expect(
        _failure(await session.read(object, maxBytes: bytes.length)),
        isA<BackupStorageNotFoundFailure>(),
      );
    },
  );

  test(
    'write receipts survive restart and never certify changed or foreign bytes',
    () async {
      final first = await select();
      final object = await create(first);
      first.dispose();
      final background = ok(
        await FolderBackupStorage(store).authorize(interactive: false),
      );
      final before = ok(await background.list(mimeType: mimeType));
      expect(before.single.id, object.id);
      expect(before.single.durability, Durability.durable);

      platform.files[object.name] = Uint8List.fromList([1, 2, 3, 4]);
      platform.files['foreign.bullmeta'] = bytes;
      final after = ok(await background.list(mimeType: mimeType));
      expect(after.map((item) => item.durability), [
        Durability.pending,
        Durability.pending,
      ]);
    },
  );

  test(
    'a new bookmark for the same folder preserves its identity and receipts',
    () async {
      final first = await select();
      final object = await create(first);

      platform.tokenOverride = 'new-bookmark';
      final reopened = await select();
      expect(reopened.account.id, first.account.id);
      final listed = ok(await reopened.list(mimeType: mimeType));
      expect(listed.single.id, object.id);
      expect(listed.single.durability, Durability.durable);
    },
  );

  test('mismatching read-back leaves the ambiguous file pending', () async {
    final session = await select();
    platform.corruptWrites = true;
    expect(
      _failure(
        await session.create(
          name: 'bull-data-one.bullmeta',
          mimeType: mimeType,
          bytes: bytes,
        ),
      ),
      isA<BackupStorageUnavailableFailure>(),
    );
    expect(
      ok(await session.list(mimeType: mimeType)).single.durability,
      Durability.pending,
    );
  });

  test(
    'cancellation preserves the grant and reselection invalidates old sessions',
    () async {
      final first = await select();
      platform.nextError = 'cancelled';
      expect(
        _failure(await storage.authorize(interactive: true)),
        isA<BackupStorageCancelledFailure>(),
      );
      final object = await create(first);

      final sameFolder = await select();
      expect(sameFolder.account.id, first.account.id);
      expect(platform.calls.where((call) => call == 'release'), isEmpty);
      expect(
        _failure(await first.list(mimeType: mimeType)),
        isA<BackupStoragePermissionRevokedFailure>(),
      );

      platform.selection = 'second';
      final second = await select();
      expect(second.account.id, isNot(first.account.id));
      expect(platform.grants, {'second'});
      platform.files[object.name] = bytes;
      expect(
        _failure(await second.delete(object)),
        isA<BackupStorageNotFoundFailure>(),
      );
      expect(platform.files, contains(object.name));
    },
  );

  test(
    'discovery reads another folder without replacing the configured grant',
    () async {
      final configured = await select();
      final object = await create(configured);
      configured.dispose();
      final stored = await store.read();

      platform.selection = 'second';
      platform.files['other.bullmeta'] = bytes;
      final view = ok(await storage.authorizeForDiscovery());
      expect(view.account.id, isNot(configured.account.id));

      expect(await store.read(), stored);
      expect(platform.grants, {'first', 'second'});
      final listed = ok(await view.list(mimeType: mimeType));
      expect(listed.map((item) => item.name), ['other.bullmeta']);
      expect(listed.single.durability, Durability.pending);

      await view.close();
      expect(platform.grants, {'first'});
      final background = ok(
        await FolderBackupStorage(store).authorize(interactive: false),
      );
      expect(background.account.id, configured.account.id);
      expect(ok(await background.list(mimeType: mimeType)).map((i) => i.id), [
        object.id,
      ]);
    },
  );

  test('discovery of the configured folder keeps its grant on close', () async {
    final configured = await select();
    final object = await create(configured);

    final view = ok(await storage.authorizeForDiscovery());
    expect(view.account.id, configured.account.id);
    expect(
      ok(await view.list(mimeType: mimeType)).single.durability,
      Durability.pending,
    );

    await view.close();
    expect(platform.grants, {'first'});
    expect(ok(await configured.list(mimeType: mimeType)).single.id, object.id);
  });

  test('a closed discovery view cannot read or list', () async {
    await select();
    final view = ok(await storage.authorizeForDiscovery());
    await view.close();

    expect(
      _failure(await view.list(mimeType: mimeType)),
      isA<BackupStorageAuthorizationRequiredFailure>(),
    );
  });

  test('a disconnect never releases a folder being picked', () async {
    final first = await select();
    final release = Completer<void>();
    platform.releaseGate = release;
    final disconnecting = first.disconnect();
    final selecting = storage.authorize(interactive: true);
    await Future<void>.delayed(Duration.zero);
    release.complete();
    ok(await disconnecting);
    final picked = ok(await selecting);

    expect(platform.grants, {'first'}, reason: 'the pick holds the tree');
    expect(
      _failure(await storage.authorize(interactive: false)),
      isA<BackupStorageAuthorizationRequiredFailure>(),
    );
    ok(
      await storage.commitAuthorization(pick: picked.account.pendingPick ?? ''),
    );
    expect(
      ok(await storage.authorize(interactive: false)).account.id,
      picked.account.id,
    );
  });

  group('grants are scoped, identified and committed', () {
    Future<StorageSession> pick(String folder, {String scope = ''}) async {
      platform.selection = folder;
      return ok(await storage.authorize(interactive: true, scope: scope));
    }

    Future<Result<void, BackupStorageFailure>> commit(
      StorageSession picked, {
      String scope = '',
      FolderBackupStorage? on,
    }) => (on ?? storage).commitAuthorization(
      scope: scope,
      pick: picked.account.pendingPick ?? '',
    );

    Future<void> settle(
      StorageSession? selected, {
      String scope = '',
      FolderBackupStorage? on,
      Set<String> keep = const {},
    }) async => ok(
      await (on ?? storage).reconcileAuthorization(
        scope: scope,
        selectedAccount: selected?.account.id,
        keepPicks: keep,
      ),
    );

    Future<String> configured({String scope = ''}) async =>
        ok(await storage.authorize(interactive: false, scope: scope))
            .account
            .displayName ??
        '';

    test(
      'a pending pick is reported until it is dropped or replaced',
      () async {
        await select();
        final first = await pick('second');
        final firstPick = first.account.pendingPick ?? '';
        expect(
          ok(await storage.isAuthorizationPending(pick: firstPick)),
          isTrue,
        );
        expect(
          ok(await storage.isAuthorizationPending(pick: 'other')),
          isFalse,
        );

        // A newer choice replaces it: the older pick can never be confirmed.
        final second = await pick('third');
        final secondPick = second.account.pendingPick ?? '';
        expect(
          ok(await storage.isAuthorizationPending(pick: firstPick)),
          isFalse,
        );
        expect(
          ok(await storage.isAuthorizationPending(pick: secondPick)),
          isTrue,
        );

        // A reconcile that keeps no pick drops it.
        ok(await storage.reconcileAuthorization());
        expect(
          ok(await storage.isAuthorizationPending(pick: secondPick)),
          isFalse,
        );
      },
    );

    test('a pick is not pending in another scope', () async {
      await select();
      final picked = await pick('second');
      expect(
        ok(
          await storage.isAuthorizationPending(
            scope: 'other',
            pick: picked.account.pendingPick ?? '',
          ),
        ),
        isFalse,
      );
    });

    test('an unconfirmed pick leaves the configured folder working', () async {
      final first = await select();
      final object = await create(first);

      final picked = await pick('second');
      expect(await configured(), 'first');
      expect(platform.grants, {'first', 'second'});
      expect(ok(await first.list(mimeType: mimeType)).single.id, object.id);

      ok(
        await storage.discardAuthorization(
          pick: picked.account.pendingPick ?? '',
        ),
      );
      expect(platform.grants, {'first'});
      expect(await configured(), 'first');
      expect(ok(await first.list(mimeType: mimeType)).single.id, object.id);
    });

    test(
      'a promotion keeps the old folder until the record is settled',
      () async {
        final first = await select();
        final picked = await pick('second');
        ok(await commit(picked));
        expect(await configured(), 'second');
        expect(platform.grants, {
          'first',
          'second',
        }, reason: 'not yet released');

        await settle(picked);
        expect(platform.grants, {'second'});
        expect(first.account.id, isNot(picked.account.id));
      },
    );

    test('a promotion the record never selected is rolled back', () async {
      final first = await select();
      final picked = await pick('second');
      ok(await commit(picked));

      // The journal write failed: it still selects the first folder.
      await settle(first);
      expect(await configured(), 'first');
      expect(platform.grants, {'first'});
    });

    test(
      'a first promotion the record never selected leaves no grant',
      () async {
        final picked = await pick('first');
        ok(await commit(picked));
        await settle(null);
        expect(
          _failure(await storage.authorize(interactive: false)),
          isA<BackupStorageAuthorizationRequiredFailure>(),
        );
        expect(platform.grants, isEmpty);
      },
    );

    test('a stale pick is never promoted', () async {
      await select();
      final stale = await pick('second');
      final fresh = await pick('third');
      expect(platform.grants, {'first', 'third'});

      expect(
        _failure(await commit(stale)),
        isA<BackupStoragePermissionRevokedFailure>(),
      );
      expect(await configured(), 'first');

      ok(await commit(fresh));
      expect(await configured(), 'third');
    });

    test('a discard names its own pick and spares another', () async {
      await select();
      final stale = await pick('second');
      final fresh = await pick('third');
      ok(
        await storage.discardAuthorization(
          pick: stale.account.pendingPick ?? '',
        ),
      );
      expect(platform.grants, {'first', 'third'}, reason: 'third is pending');
      ok(await commit(fresh));
      await settle(fresh);

      // A discard that names another pick changes nothing.
      final other = await pick('fourth');
      ok(await storage.discardAuthorization(pick: 'not-a-pick'));
      ok(await commit(other));
    });

    test(
      'a pick cannot be promoted twice before the record is settled',
      () async {
        await select();
        final first = await pick('second');
        ok(await commit(first));
        final second = await pick('third');
        expect(_failure(await commit(second)), isA<BackupStorageFailure>());
        await settle(first, keep: {second.account.pendingPick ?? ''});
        ok(await commit(second));
      },
    );

    test('each scope keeps its own folder', () async {
      await select(scope: 'a');
      platform.selection = 'second';
      await select(scope: 'b');
      expect(await configured(scope: 'a'), 'first');
      expect(await configured(scope: 'b'), 'second');

      final picked = await pick('third', scope: 'b');
      ok(await commit(picked, scope: 'b'));
      await settle(picked, scope: 'b');
      expect(await configured(scope: 'a'), 'first');
      expect(await configured(scope: 'b'), 'third');
      expect(platform.grants, {'first', 'third'});
      expect(
        _failure(await storage.authorize(interactive: false, scope: 'c')),
        isA<BackupStorageAuthorizationRequiredFailure>(),
      );
    });

    test('a folder shared by two scopes is released with the last', () async {
      await select(scope: 'a');
      await select(scope: 'b');
      expect(platform.grants, {'first'});

      final second = await pick('second', scope: 'b');
      ok(await commit(second, scope: 'b'));
      await settle(second, scope: 'b');
      expect(platform.grants, {'first', 'second'});
      expect(await configured(scope: 'a'), 'first');

      final third = await pick('third', scope: 'a');
      ok(await commit(third, scope: 'a'));
      await settle(third, scope: 'a');
      expect(platform.grants, {'second', 'third'});
    });

    test('commit and discard without a pick change nothing', () async {
      await select();
      final stored = await store.read();
      expect(
        _failure(await commit(await select())),
        isA<BackupStorageFailure>(),
      );
      ok(await storage.discardAuthorization(pick: 'none'));
      await settle(null);
      expect(await store.read(), isNot(contains('pending')));
      expect(platform.grants, {'first'});
      expect(stored, isNotNull);
    });

    group('after an interruption', () {
      late FolderBackupStorage restarted;

      setUp(() => restarted = FolderBackupStorage(store));

      Future<void> reconcile({
        StorageSession? selected,
        Set<String> keep = const {},
      }) async => ok(
        await restarted.reconcileAuthorization(
          selectedAccount: selected?.account.id,
          keepPicks: keep,
        ),
      );

      test(
        'a pending pick nothing refers to is dropped and released',
        () async {
          await select();
          await pick('second');
          ok(await storage.reconcileAuthorization());
          expect(platform.grants, {'first'});
          expect(await configured(), 'first');
        },
      );

      test('a pending pick a staged record refers to is kept', () async {
        await select();
        final picked = await pick('second');
        await reconcile(keep: {picked.account.pendingPick ?? ''});
        expect(platform.grants, {'first', 'second'});
        ok(await commit(picked));
        expect(await configured(), 'second');
      });

      test('a restart after the promotion settles on the record', () async {
        final first = await select();
        final picked = await pick('second');
        ok(await commit(picked));

        await reconcile(selected: first);
        expect(await configured(), 'first');
        expect(platform.grants, {'first'});
      });

      test('a restart after the record was written releases the old', () async {
        await select();
        final picked = await pick('second');
        ok(await commit(picked));

        await reconcile(selected: picked);
        expect(await configured(), 'second');
        expect(platform.grants, {'second'});
      });

      test(
        'a permission this storage never recorded is never released',
        () async {
          await select();
          platform.grants.add('another-owner');

          ok(await storage.reconcileAuthorization());
          expect(platform.grants, {'first', 'another-owner'});
          expect(
            platform.calls.where((call) => call == 'persisted'),
            isEmpty,
            reason: 'the app’s permissions are never enumerated',
          );
        },
      );
    });

    test(
      'discovery views of one tree release it only when all closed',
      () async {
        platform.selection = 'second';
        final one = ok(await storage.authorizeForDiscovery());
        final two = ok(await storage.authorizeForDiscovery());
        await one.close();
        expect(platform.grants, {'second'});
        expect(ok(await two.list(mimeType: mimeType)), isEmpty);
        await two.close();
        expect(platform.grants, isEmpty);
      },
    );

    test('a discovery view closing spares a tree a scope configured', () async {
      platform.selection = 'second';
      final view = ok(await storage.authorizeForDiscovery());
      final picked = await pick('second');
      ok(await commit(picked));
      await settle(picked);

      await view.close();
      expect(platform.grants, {'second'});
      expect(await configured(), 'second');
    });

    test('discovery never releases a folder another scope uses', () async {
      await select(scope: 'a');
      final view = ok(await storage.authorizeForDiscovery());
      await view.close();
      expect(platform.grants, {'first'});
      expect(await configured(scope: 'a'), 'first');
    });
  });

  test('a repeated failure is logged once and its recovery noted', () async {
    final session = await select();
    final messages = <String>[];
    final subscription = log.logger.logger.onRecord.listen(
      (record) => messages.add(
        record.message.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), ''),
      ),
    );
    addTearDown(subscription.cancel);

    for (var i = 0; i < 3; i++) {
      platform.nextError = 'unavailable';
      expect(
        _failure(
          await session.create(
            name: 'bull-data-a.bullmeta',
            mimeType: mimeType,
            bytes: bytes,
          ),
        ),
        isA<BackupStorageUnavailableFailure>(),
      );
    }
    // Other operations succeeding is not a recovery of the failing write.
    ok(await session.list(mimeType: mimeType));
    ok(await storage.reconcileAuthorization());
    expect(messages, hasLength(1));

    ok(
      await session.create(
        name: 'bull-data-b.bullmeta',
        mimeType: mimeType,
        bytes: bytes,
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(messages, [
      'backup_storage.folder.failed op=create failure=BackupStorageFailure cause=platform code=unavailable',
      'backup_storage.folder.recovered op=create',
    ]);
  });

  test('an expired operation waiting for the store never runs', () async {
    final session = await select();
    platform.calls.clear();
    final release = Completer<void>();
    platform.releaseGate = release;
    final expireIoTimers = <void Function()>[];

    await runZoned(
      () async {
        final disconnecting = session.disconnect();
        final listing = session.list(mimeType: mimeType);
        await Future<void>.delayed(Duration.zero);
        expect(platform.calls, ['release']);
        expect(expireIoTimers, hasLength(2));

        for (final expire in expireIoTimers) {
          expire();
        }
        expect(_failure(await listing), isA<BackupStorageUnavailableFailure>());
        expect(
          _failure(await disconnecting),
          isA<BackupStorageUnavailableFailure>(),
        );

        release.complete();
        await Future<void>.delayed(Duration.zero);
        expect(platform.calls, ['release']);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (_, parent, zone, duration, callback) {
          final timer = parent.createTimer(zone, duration, callback);
          if (duration == const Duration(seconds: 30)) {
            expireIoTimers.add(() {
              timer.cancel();
              zone.run(callback);
            });
          }
          return timer;
        },
      ),
    );
  });

  test('a platform failure is logged with its code and nothing else', () async {
    final session = await select();
    final messages = <String>[];
    final subscription = log.logger.logger.onRecord.listen(
      (record) => messages.add(
        record.message.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), ''),
      ),
    );
    addTearDown(subscription.cancel);

    platform.nextError = 'quotaExceeded';
    expect(
      _failure(
        await session.create(
          name: 'bull-data-secret-name.bullmeta',
          mimeType: mimeType,
          bytes: bytes,
        ),
      ),
      isA<BackupStorageQuotaExceededFailure>(),
    );
    platform.nextError = 'vendor-specific-code';
    expect(
      _failure(
        await session.create(
          name: 'bull-data-secret-name.bullmeta',
          mimeType: mimeType,
          bytes: bytes,
        ),
      ),
      isA<BackupStorageUnexpectedFailure>(),
    );
    await Future<void>.delayed(Duration.zero);

    expect(messages, [
      'backup_storage.folder.failed op=create failure=BackupStorageFailure'
          ' cause=platform code=quotaExceeded',
      'backup_storage.folder.failed op=create failure=BackupStorageFailure'
          ' cause=platform code=other',
    ]);
  });

  test('platform failures map to typed failures', () async {
    final session = await select();
    platform.nextError = 'quotaExceeded';
    expect(
      _failure(
        await session.create(
          name: 'bull-data-one.bullmeta',
          mimeType: mimeType,
          bytes: bytes,
        ),
      ),
      isA<BackupStorageQuotaExceededFailure>(),
    );
    platform.grants.clear();
    expect(
      _failure(await storage.authorize(interactive: false)),
      isA<BackupStoragePermissionRevokedFailure>(),
    );
    expect(
      _failure(await session.list(mimeType: mimeType)),
      isA<BackupStoragePermissionRevokedFailure>(),
    );
  });
}

BackupStorageFailure _failure<T>(Result<T, BackupStorageFailure> result) =>
    (result as Err<T, BackupStorageFailure>).failure;

final class _Store implements FolderGrantStore {
  String? _state;
  Future<void> _tail = Future<void>.value();
  bool rejectWrites = false;

  @override
  Future<T> exclusive<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<String?> read() async => _state;

  @override
  Future<void> write(String? state) async {
    if (rejectWrites) throw const FormatException('Fake journal write failed');
    _state = state;
  }
}

final class _FolderPlatform {
  final calls = <String>[];
  final readLimits = <int>[];
  final mutationTimeouts = <int?>[];
  final grants = <String>{};
  final _folders = <String, Map<String, Uint8List>>{};
  final _accounts = <String, String>{};
  final _leases = <String, String>{};
  var _leaseCount = 0;
  String selection = 'first';
  String? tokenOverride;
  String? bookmarkOnPersist;
  bool staleBookmark = false;
  bool readOnly = false;
  int loadingListings = 0;
  bool corruptWrites = false;
  String? nextError;
  Completer<void>? releaseGate;
  Completer<void>? pickGate;

  Map<String, Uint8List> get files => _folders.putIfAbsent(selection, () => {});

  Future<Object?> invoke(MethodCall call) async {
    calls.add(call.method);
    final code = nextError;
    if (code != null) {
      nextError = null;
      throw PlatformException(code: code);
    }
    if (call.method == 'persisted') return grants.toList();
    if (call.method == 'pickVaultFolder') {
      await pickGate?.future;
      final token = tokenOverride ?? selection;
      final lease = 'lease-${_leaseCount++}';
      _leases[lease] = token;
      _accounts[token] = selection;
      return {
        'token': token,
        'id': selection,
        'name': selection,
        'lease': lease,
      };
    }
    if (call.method == 'pick') {
      await pickGate?.future;
      final args = call.arguments as Map<Object?, Object?>;
      if (readOnly && args['purpose'] != 'discovery') {
        throw PlatformException(code: 'permissionRevoked');
      }
      final token = tokenOverride ?? selection;
      grants.add(token);
      _accounts[token] = selection;
      return {'token': token, 'id': selection, 'name': selection};
    }
    final args = call.arguments as Map<Object?, Object?>;
    final token = args['token'] as String;
    final lease = args['lease'] as String?;
    if (call.method == 'closeSelection') {
      _leases.remove(lease);
      return null;
    }
    if (call.method == 'release') {
      await releaseGate?.future;
      grants.remove(token);
      return null;
    }
    if (lease == null ? !grants.contains(token) : _leases[lease] != token) {
      throw PlatformException(code: 'permissionRevoked');
    }
    final account = _accounts[token];
    if (account == null) throw StateError('Missing fake account');
    if (staleBookmark && token == 'first') {
      if (call.method != 'inspect') {
        throw PlatformException(code: 'bookmarkStale');
      }
      if (args['accountId'] != account) {
        throw PlatformException(code: 'permissionRevoked');
      }
      grants.add('renewed');
      _accounts['renewed'] = account;
      return {'id': account, 'name': account, 'renewedToken': 'renewed'};
    }
    final files = _folders.putIfAbsent(account, () => {});
    final id = args['id'] as String?;
    if (call.method == 'create' || call.method == 'delete') {
      mutationTimeouts.add(args['timeoutMs'] as int?);
    }
    switch (call.method) {
      case 'persistSelection':
        if (bookmarkOnPersist case final bookmark?) {
          grants.add(bookmark);
          _accounts[bookmark] = account;
          return bookmark;
        }
        grants.add(token);
        return null;
      case 'inspect':
        return {'id': account, 'name': account};
      case 'list':
        if (loadingListings > 0) {
          loadingListings--;
          throw PlatformException(code: 'unavailable');
        }
        return [
          for (final name in files.keys) {'id': name, 'name': name},
        ];
      case 'listBounded':
        final limit = args['maxObjects'] as int;
        // A provider still loading answers with a partial page.
        final loading = loadingListings > 0;
        if (loading) loadingListings--;
        return {
          'objects': [
            for (final name in files.keys.take(loading ? 1 : limit))
              {'id': name, 'name': name},
          ],
          'truncated': loading || files.length > limit,
        };
      case 'create':
        final name = args['name'] as String;
        files[name] = corruptWrites
            ? Uint8List.fromList([1, 2, 3, 4])
            : args['bytes'] as Uint8List;
        return {'id': name, 'name': name, 'size': files[name]?.length};
      case 'read':
        readLimits.add(args['maxBytes'] as int);
        final bytes = files[id];
        if (bytes == null) throw PlatformException(code: 'notFound');
        if (bytes.length > (args['maxBytes'] as int)) {
          throw PlatformException(code: 'tooLarge');
        }
        return bytes;
      case 'delete':
        if (files.remove(id) == null) throw PlatformException(code: 'notFound');
        return null;
      default:
        throw StateError('Unexpected method');
    }
  }
}
