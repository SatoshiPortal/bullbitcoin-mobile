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
  const mimeType = 'application/vnd.bull.backup+bip138';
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
    ok(await storage.authorize(interactive: true, scope: scope)).dispose();
    ok(await storage.commitAuthorization(scope: scope));
    return ok(await storage.authorize(interactive: false, scope: scope));
  }

  group('Folder contract', () {
    setUp(() async {
      (await select()).dispose();
    });

    storageContract(() => storage, matchByExtension: true);
  });

  Future<StoredObject> create(StorageSession session) async => ok(
    await session.create(
      name: 'bull-data-one.bip138',
      mimeType: mimeType,
      bytes: bytes,
    ),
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
      platform.files['foreign.bip138'] = bytes;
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
      platform.files['foreign.bip138'] = bytes;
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
          name: 'bull-data-one.bip138',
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
      platform.files['other.bip138'] = bytes;
      final view = ok(await storage.authorizeForDiscovery());
      expect(view.account.id, isNot(configured.account.id));

      expect(await store.read(), stored);
      expect(platform.grants, {'first', 'second'});
      final listed = ok(await view.list(mimeType: mimeType));
      expect(listed.map((item) => item.name), ['other.bip138']);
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

  test('a pick of a folder released meanwhile fails instead of storing a dead grant', () async {
    final first = await select();
    final release = Completer<void>();
    platform.releaseGate = release;
    final disconnecting = first.disconnect();
    final selecting = storage.authorize(interactive: true);
    await Future<void>.delayed(Duration.zero);
    release.complete();
    ok(await disconnecting);
    expect(
      _failure(await selecting),
      isA<BackupStoragePermissionRevokedFailure>(),
    );
    expect(
      _failure(await storage.authorize(interactive: false)),
      isA<BackupStorageAuthorizationRequiredFailure>(),
    );
    expect(
      _failure(await first.list(mimeType: mimeType)),
      isA<BackupStorageAuthorizationRequiredFailure>(),
    );
  });

  group('grants are scoped and committed', () {
    Future<void> pick(String folder, {String scope = ''}) async {
      platform.selection = folder;
      ok(await storage.authorize(interactive: true, scope: scope)).dispose();
    }

    Future<String> configured({String scope = ''}) async =>
        ok(await storage.authorize(interactive: false, scope: scope))
            .account
            .displayName!;

    test('an unconfirmed pick leaves the configured folder working', () async {
      final first = await select();
      final object = await create(first);

      await pick('second');
      expect(await configured(), 'first');
      expect(platform.grants, {'first', 'second'});
      expect(ok(await first.list(mimeType: mimeType)).single.id, object.id);

      ok(await storage.discardAuthorization());
      expect(platform.grants, {'first'});
      expect(await configured(), 'first');
      expect(ok(await first.list(mimeType: mimeType)).single.id, object.id);
    });

    test(
      'a confirmed pick replaces and releases the previous folder',
      () async {
        await select();
        await pick('second');
        ok(await storage.commitAuthorization());
        expect(await configured(), 'second');
        expect(platform.grants, {'second'});
      },
    );

    test('a new pick drops the earlier pending one', () async {
      await select();
      await pick('second');
      await pick('third');
      expect(platform.grants, {'first', 'third'});
      ok(await storage.commitAuthorization());
      expect(await configured(), 'third');
      expect(platform.grants, {'third'});
    });

    test('each scope keeps its own folder', () async {
      await select(scope: 'a');
      platform.selection = 'second';
      await select(scope: 'b');
      expect(await configured(scope: 'a'), 'first');
      expect(await configured(scope: 'b'), 'second');

      await pick('third', scope: 'b');
      ok(await storage.commitAuthorization(scope: 'b'));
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

      await pick('second', scope: 'b');
      ok(await storage.commitAuthorization(scope: 'b'));
      expect(platform.grants, {'first', 'second'});
      expect(await configured(scope: 'a'), 'first');

      await pick('third', scope: 'a');
      ok(await storage.commitAuthorization(scope: 'a'));
      expect(platform.grants, {'second', 'third'});
    });

    test('discovery never releases a folder another scope uses', () async {
      await select(scope: 'a');
      final view = ok(await storage.authorizeForDiscovery());
      await view.close();
      expect(platform.grants, {'first'});
      expect(await configured(scope: 'a'), 'first');
    });

    test('commit and discard without a pick change nothing', () async {
      await select();
      final stored = await store.read();
      ok(await storage.commitAuthorization());
      ok(await storage.discardAuthorization());
      expect(await store.read(), stored);
      expect(platform.grants, {'first'});
    });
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
          name: 'bull-data-secret-name.bip138',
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
          name: 'bull-data-secret-name.bip138',
          mimeType: mimeType,
          bytes: bytes,
        ),
      ),
      isA<BackupStorageUnexpectedFailure>(),
    );
    await Future<void>.delayed(Duration.zero);

    expect(messages, [
      'backup_storage.folder.failed failure=BackupStorageFailure'
          ' cause=platform code=quotaExceeded',
      'backup_storage.folder.failed failure=BackupStorageFailure'
          ' cause=platform code=other',
    ]);
  });

  test('platform failures map to typed failures', () async {
    final session = await select();
    platform.nextError = 'quotaExceeded';
    expect(
      _failure(
        await session.create(
          name: 'bull-data-one.bip138',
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
    _state = state;
  }
}

final class _FolderPlatform {
  final calls = <String>[];
  final grants = <String>{};
  final _folders = <String, Map<String, Uint8List>>{};
  final _accounts = <String, String>{};
  String selection = 'first';
  String? tokenOverride;
  bool corruptWrites = false;
  String? nextError;
  Completer<void>? releaseGate;

  Map<String, Uint8List> get files => _folders.putIfAbsent(selection, () => {});

  Future<Object?> invoke(MethodCall call) async {
    calls.add(call.method);
    final code = nextError;
    if (code != null) {
      nextError = null;
      throw PlatformException(code: code);
    }
    if (call.method == 'pick') {
      final token = tokenOverride ?? selection;
      grants.add(token);
      _accounts[token] = selection;
      return {'token': token, 'id': selection, 'name': selection};
    }
    final args = call.arguments as Map<Object?, Object?>;
    final token = args['token'] as String;
    if (call.method == 'release') {
      await releaseGate?.future;
      grants.remove(token);
      return null;
    }
    if (!grants.contains(token)) {
      throw PlatformException(code: 'permissionRevoked');
    }
    final account = _accounts[token];
    if (account == null) throw StateError('Missing fake account');
    final files = _folders.putIfAbsent(account, () => {});
    final id = args['id'] as String?;
    switch (call.method) {
      case 'inspect':
        return {'id': account, 'name': account};
      case 'list':
        return [
          for (final name in files.keys) {'id': name, 'name': name},
        ];
      case 'create':
        final name = args['name'] as String;
        files[name] = corruptWrites
            ? Uint8List.fromList([1, 2, 3, 4])
            : args['bytes'] as Uint8List;
        return {'id': name, 'name': name, 'size': files[name]?.length};
      case 'read':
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
