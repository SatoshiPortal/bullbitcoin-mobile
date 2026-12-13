import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bull_tor/tor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:mempool/mempool.dart';
import 'package:mempool/migration.dart';
import 'package:mempool/src/data/mempool_store.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sqlite3/sqlite3.dart';

const defaults = <Network, String>{
  BitcoinNetwork.mainnet: 'main.example',
  BitcoinNetwork.testnet: 'test.example',
  LiquidNetwork.mainnet: 'liquid.example',
  LiquidNetwork.testnet: 'liquid-test.example',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final childDirectory = Platform.environment['S1A_TEST_DIRECTORY'];
  if (childDirectory != null) {
    test('crash child', () async {
      final directory = Directory(childDirectory);
      final entries = (jsonDecode(
        await File('${directory.path}/fixture-keystore.json').readAsString(),
      ) as Map<String, dynamic>).cast<String, String>();
      FakeSecureStoragePlatform(entries: entries).install();
      final keys = Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => directory.path,
      ).databaseKeys(module: 'mempool');
      final lease = await NativeFileGate(
        File('${directory.path}/gate'),
      ).acquire(exclusive: true, timeout: Duration.zero) as ExclusiveAdmission;
      final step = Platform.environment['S1A_TEST_STEP'];
      final participant = MempoolImport(
        file: File('${directory.path}/mempool.sqlite'),
        defaultServers: defaults,
        testingKeys: keys,
        checkpoint: (point) async {
          if (point == step) {
            final pending = File('${directory.path}/checkpoint.tmp');
            await pending.writeAsString('$pid', flush: true);
            await pending.rename('${directory.path}/checkpoint');
            await Completer<void>().future;
          }
        },
      );
      final owner = (await participant.prepare(
        lease,
        OwnerOrigin.fresh,
      ) as Ok<PreparedOwner, LegacyImportFailure>).value;
      if (step != null && step.startsWith('import')) {
        expect(
          await owner.importLegacy(
            LegacySource(File('${directory.path}/legacy.sqlite'), 16),
          ),
          isA<Ok>(),
        );
      } else {
        expect(await owner.initializeFresh(), isA<Ok>());
      }
      expect(await owner.close(), isA<Ok>());
      await lease.close();
    });
    return;
  }

  late Directory directory;
  late FakeSecureStoragePlatform keystore;
  late DatabaseKeys keys;
  late NativeFileGate gate;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('mempool-import-');
    keystore = FakeSecureStoragePlatform()..install();
    keys = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => directory.path,
    ).databaseKeys(module: 'mempool');
    gate = NativeFileGate(File('${directory.path}/gate'));
  });
  tearDown(() async {
    await LifecycleAdmission.retryQuarantined();
    await directory.delete(recursive: true);
  });

  MempoolImport participant() => MempoolImport(
    file: File('${directory.path}/mempool.sqlite'),
    defaultServers: defaults,
    testingKeys: keys,
  );

  Future<PreparedOwner> prepare(ExclusiveAdmission lease) async {
    final prepared = await participant().prepare(lease, OwnerOrigin.legacy);
    expect(prepared, isA<Ok>());
    return (prepared as Ok<PreparedOwner, LegacyImportFailure>).value;
  }

  void legacy({bool empty = false}) {
    final db = sqlite3.open('${directory.path}/legacy.sqlite');
    db.execute(
      'CREATE TABLE mempool_servers (url TEXT NOT NULL,is_testnet INTEGER NOT NULL,is_liquid INTEGER NOT NULL,is_custom INTEGER NOT NULL,enable_ssl INTEGER NOT NULL DEFAULT 1,PRIMARY KEY(url,is_testnet,is_liquid))',
    );
    db.execute(
      'CREATE TABLE mempool_settings (network TEXT PRIMARY KEY NOT NULL,use_for_fee_estimation INTEGER NOT NULL DEFAULT 1)',
    );
    if (!empty) {
      db.execute(
        "INSERT INTO mempool_servers VALUES ('EXACT.example/path',1,0,1,0)",
      );
      db.execute(
        "INSERT INTO mempool_settings VALUES ('unknown-future-network',0)",
      );
    }
    db.userVersion = 16;
    db.close();
  }

  Future<void> verify({required bool fresh, bool empty = false}) async {
    final shared = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    expect(
      await participant().inspect(shared),
      isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
        (r) => r.value,
        'readiness',
        fresh ? OwnerReadiness.initialized : OwnerReadiness.imported,
      ),
    );
    final opened = await MempoolStore.open(
      File('${directory.path}/mempool.sqlite'),
      shared,
      existing: true,
      testingKeys: keys,
    );
    final store = (opened as Ok<MempoolStore, DatabaseOpenFailure>).value;
    final servers = await store.database
        .customSelect('SELECT * FROM mempool_servers')
        .get();
    final ownerSettingsTable = await store.database
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'mempool_settings'",
        )
        .get();
    expect(ownerSettingsTable, isEmpty);
    if (fresh) {
      expect(servers.length, 4);
    } else if (empty) {
      expect(servers, isEmpty);
    } else {
      expect(servers.single.data, {
        'url': 'EXACT.example/path',
        'network': 'bitcoinTestnet',
        'is_custom': 1,
        'enable_ssl': 0,
      });
    }
    await shared.close();
  }

  for (final empty in [false, true]) {
    test(
      'imports every server column exactly, empty=$empty, receipt prevents source reread',
      () async {
        legacy(empty: empty);
        final lease = await gate.acquire(
          exclusive: true,
          timeout: Duration.zero,
        ) as ExclusiveAdmission;
        final owner = await prepare(lease);
        final source = LegacySource(
          File('${directory.path}/legacy.sqlite'),
          16,
        );
        expect(await owner.importLegacy(source), isA<Ok>());
        if (!empty) {
          final retained = sqlite3.open(
            source.file.path,
            mode: OpenMode.readOnly,
          );
          try {
            expect(
              retained
                  .select('SELECT * FROM mempool_settings')
                  .map((row) => row.values.toList())
                  .toList(),
              [
                ['unknown-future-network', 0],
              ],
              reason: 'the unread legacy setting stays verbatim in the source',
            );
          } finally {
            retained.close();
          }
        }
        await source.file.delete();
        expect(await owner.importLegacy(source), isA<Ok>());
        expect(await owner.importLegacy(source), isA<Ok>());
        expect(await owner.close(), isA<Ok>());
        await lease.close();
        await verify(fresh: false, empty: empty);
      },
    );
  }

  test(
    'a verified runtime store is consumed once by its own admission',
    () async {
      final exclusive = await gate.acquire(
        exclusive: true,
        timeout: Duration.zero,
      ) as ExclusiveAdmission;
      final owner = await prepare(exclusive);
      expect(await owner.initializeFresh(), isA<Ok>());
      expect(await owner.close(), isA<Ok>());
      await exclusive.close();

      final participant = MempoolImport(
        file: File('${directory.path}/mempool.sqlite'),
        defaultServers: defaults,
        testingKeys: keys,
        retainRuntimeStore: true,
      );
      final first = await gate.acquire(
        exclusive: false,
        timeout: Duration.zero,
      ) as RuntimeAdmission;
      addTearDown(first.close);
      final other = await gate.acquire(
        exclusive: false,
        timeout: Duration.zero,
      ) as RuntimeAdmission;
      addTearDown(other.close);

      expect(await participant.inspect(first), isA<Ok>());
      expect(participant.takeRuntimeStore(other), isNull);
      final store = participant.takeRuntimeStore(first);
      if (store == null) {
        fail('The admission must keep the verified store open');
      }
      expect(participant.takeRuntimeStore(first), isNull);
      expect(await store.database.customSelect('SELECT 1').get(), hasLength(1));

      expect(await participant.inspect(other), isA<Ok>());
      await other.close();
      expect(participant.takeRuntimeStore(other), isNull);
      await first.close();
      final next = await gate.acquire(exclusive: true, timeout: Duration.zero);
      await next.close();
    },
  );

  test(
    'pending schema is not readiness and fresh initialization is atomic',
    () async {
      final lease = await gate.acquire(
        exclusive: true,
        timeout: Duration.zero,
      ) as ExclusiveAdmission;
      final owner = await prepare(lease);
      expect(
        await owner.receipt(),
        isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
          (r) => r.value,
          'pending',
          OwnerReadiness.pending,
        ),
      );
      expect(await owner.initializeFresh(), isA<Ok>());
      expect(await owner.initializeFresh(), isA<Ok>());
      expect(await owner.close(), isA<Ok>());
      await lease.close();
      await verify(fresh: true);
    },
  );

  test('existing encrypted file with missing key is preserved', () async {
    final lease = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    final owner = await prepare(lease);
    expect(await owner.initializeFresh(), isA<Ok>());
    expect(await owner.close(), isA<Ok>());
    await lease.close();
    final file = File('${directory.path}/mempool.sqlite');
    final before = await file.readAsBytes();
    keystore.entries.clear();
    final shared = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    expect(await participant().inspect(shared), isA<Err>());
    await shared.close();
    expect(await file.readAsBytes(), before);
    expect(keystore.entries, isEmpty);
  });

  test(
    'locked keystore is deferred and orphan WAL cannot provision a key',
    () async {
      final lease = await gate.acquire(
        exclusive: true,
        timeout: Duration.zero,
      ) as ExclusiveAdmission;
      keystore.locked = true;
      expect(
        await participant().prepare(lease, OwnerOrigin.fresh),
        isA<Err<PreparedOwner, LegacyImportFailure>>().having(
          (r) => r.failure,
          'deferred',
          isA<LegacyImportDeferred>(),
        ),
      );
      keystore.locked = false;
      await File('${directory.path}/mempool.sqlite-wal')
          .writeAsString('orphan');
      expect(await participant().prepare(lease, OwnerOrigin.fresh), isA<Err>());
      expect(keystore.entries, isEmpty);
      expect(File('${directory.path}/mempool.sqlite').existsSync(), isFalse);
      await lease.close();
    },
  );

  test(
    'later Mempool edits survive two imports with a committed receipt',
    () async {
      legacy();
      final source = LegacySource(File('${directory.path}/legacy.sqlite'), 16);
      for (var iteration = 0; iteration < 3; iteration++) {
        final lease = await gate.acquire(
          exclusive: true,
          timeout: Duration.zero,
        ) as ExclusiveAdmission;
        final owner = await prepare(lease);
        expect(await owner.importLegacy(source), isA<Ok>());
        expect(await owner.close(), isA<Ok>());
        final opened = await MempoolStore.open(
          File('${directory.path}/mempool.sqlite'),
          lease,
          existing: true,
          testingKeys: keys,
        );
        final store = (opened as Ok<MempoolStore, DatabaseOpenFailure>).value;
        if (iteration == 0) {
          await store.database.customStatement(
            'UPDATE mempool_servers SET enable_ssl = 1',
          );
        }
        expect(
          (await store.database
                  .customSelect('SELECT enable_ssl FROM mempool_servers')
                  .getSingle())
              .read<int>('enable_ssl'),
          1,
        );
        await lease.close();
      }
    },
  );

  test('imports every legacy network combination as its stored code', () async {
    final db = sqlite3.open('${directory.path}/legacy.sqlite');
    db.execute(
      'CREATE TABLE mempool_servers (url TEXT NOT NULL,is_testnet INTEGER NOT NULL,is_liquid INTEGER NOT NULL,is_custom INTEGER NOT NULL,enable_ssl INTEGER NOT NULL DEFAULT 1,PRIMARY KEY(url,is_testnet,is_liquid))',
    );
    db.execute(
      'CREATE TABLE mempool_settings (network TEXT PRIMARY KEY NOT NULL,use_for_fee_estimation INTEGER NOT NULL DEFAULT 1)',
    );
    for (final (url, isTestnet, isLiquid) in [
      ('btc-main.example', 0, 0),
      ('btc-test.example', 1, 0),
      ('liq-main.example', 0, 1),
      ('liq-test.example', 1, 1),
    ]) {
      db.execute('INSERT INTO mempool_servers VALUES (?, ?, ?, 0, 1)', [
        url,
        isTestnet,
        isLiquid,
      ]);
    }
    db.userVersion = 16;
    db.close();

    final lease = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    final owner = await prepare(lease);
    expect(
      await owner.importLegacy(
        LegacySource(File('${directory.path}/legacy.sqlite'), 16),
      ),
      isA<Ok>(),
    );
    expect(await owner.close(), isA<Ok>());
    await lease.close();

    final shared = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    final opened = await MempoolStore.open(
      File('${directory.path}/mempool.sqlite'),
      shared,
      existing: true,
      testingKeys: keys,
    );
    final store = (opened as Ok<MempoolStore, DatabaseOpenFailure>).value;
    final rows = await store.database
        .customSelect('SELECT url, network FROM mempool_servers')
        .get();
    expect(
      {
        for (final row in rows)
          row.read<String>('url'): row.read<String>('network'),
      },
      {
        'btc-main.example': 'bitcoinMainnet',
        'btc-test.example': 'bitcoinTestnet',
        'liq-main.example': 'liquidMainnet',
        'liq-test.example': 'liquidTestnet',
      },
      reason: '(is_testnet, is_liquid) must decode as (testnet, liquid) codes',
    );
    await shared.close();
  });

  const legacyServersSchema =
      'CREATE TABLE mempool_servers (url TEXT NOT NULL,is_testnet INTEGER NOT NULL,is_liquid INTEGER NOT NULL,is_custom INTEGER NOT NULL,enable_ssl INTEGER NOT NULL DEFAULT 1,PRIMARY KEY(url,is_testnet,is_liquid))';
  const legacyUnkeyedServersSchema =
      'CREATE TABLE mempool_servers (url TEXT NOT NULL,is_testnet INTEGER NOT NULL,is_liquid INTEGER NOT NULL,is_custom INTEGER NOT NULL,enable_ssl INTEGER NOT NULL DEFAULT 1)';
  const legacySettingsSchema =
      'CREATE TABLE mempool_settings (network TEXT PRIMARY KEY NOT NULL,use_for_fee_estimation INTEGER NOT NULL DEFAULT 1)';

  void writeLegacyServers(
    List<(String, int, int)> rows, {
    bool primaryKey = true,
  }) {
    final db = sqlite3.open('${directory.path}/legacy.sqlite');
    db.execute(primaryKey ? legacyServersSchema : legacyUnkeyedServersSchema);
    db.execute(legacySettingsSchema);
    for (final (url, isTestnet, isLiquid) in rows) {
      db.execute('INSERT INTO mempool_servers VALUES (?, ?, ?, 0, 1)', [
        url,
        isTestnet,
        isLiquid,
      ]);
    }
    db.userVersion = 16;
    db.close();
  }

  Future<void> expectImportRejected() async {
    final lease = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    final owner = await prepare(lease);
    expect(
      await owner.importLegacy(
        LegacySource(File('${directory.path}/legacy.sqlite'), 16),
      ),
      isA<Err>(),
    );
    expect(await owner.close(), isA<Ok>());
    await lease.close();
  }

  Future<(List<List<Object?>>, bool)> readImportedRows() async {
    final shared = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    final opened = await MempoolStore.open(
      File('${directory.path}/mempool.sqlite'),
      shared,
      existing: true,
      testingKeys: keys,
    );
    final store = (opened as Ok<MempoolStore, DatabaseOpenFailure>).value;
    final servers = await store.database
        .customSelect('SELECT url, network FROM mempool_servers')
        .get();
    final ownerSettingsTable = await store.database
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'mempool_settings'",
        )
        .get();
    await shared.close();
    return (
      [for (final row in servers) row.data.values.toList()],
      ownerSettingsTable.isNotEmpty,
    );
  }

  test('refuses an out-of-schema legacy flag without writing', () async {
    writeLegacyServers([('bad.example', 2, 0)]);
    await expectImportRejected();

    final (servers, hasOwnerSettings) = await readImportedRows();
    expect(servers, isEmpty);
    expect(hasOwnerSettings, isFalse);
  });

  test('refuses a duplicated legacy (url, network) without writing', () async {
    writeLegacyServers([
      ('dup.example', 0, 0),
      ('dup.example', 0, 0),
    ], primaryKey: false);
    await expectImportRejected();

    final (servers, hasOwnerSettings) = await readImportedRows();
    expect(servers, isEmpty);
    expect(hasOwnerSettings, isFalse);
  });

  test('imports the same URL under two distinct networks', () async {
    writeLegacyServers([('shared.example', 0, 0), ('shared.example', 0, 1)]);

    final lease = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    final owner = await prepare(lease);
    expect(
      await owner.importLegacy(
        LegacySource(File('${directory.path}/legacy.sqlite'), 16),
      ),
      isA<Ok>(),
    );
    expect(await owner.close(), isA<Ok>());
    await lease.close();

    final (servers, _) = await readImportedRows();
    expect(servers.map((row) => (row[0], row[1])).toSet(), {
      ('shared.example', 'bitcoinMainnet'),
      ('shared.example', 'liquidMainnet'),
    });
  });

  for (final step in [
    'fresh-schema',
    'fresh-seeds',
    'fresh-receipt',
    'fresh-commit',
    'import-servers-rows',
    'import-verify',
    'import-commit',
  ]) {
    test('pilot SIGKILL at $step replays twice', () async {
      final fresh = step.startsWith('fresh');
      if (!fresh) legacy();
      expect(await keys.getOrCreate(name: 'main'), isA<Ok>());
      // Disposable, generated test DEK only; never an application/user key.
      await File('${directory.path}/fixture-keystore.json')
          .writeAsString(jsonEncode(keystore.entries), flush: true);
      final child = await Process.start(
        'fvm',
        [
          'flutter',
          'test',
          'test/mempool_import_test.dart',
          '--reporter',
          'expanded',
        ],
        environment: {
          'S1A_TEST_DIRECTORY': directory.path,
          'S1A_TEST_STEP': step,
        },
      );
      final output = child.stdout.transform(utf8.decoder).join();
      final errors = child.stderr.transform(utf8.decoder).join();
      final checkpoint = File('${directory.path}/checkpoint');
      final timer = Stopwatch()..start();
      try {
        while (!await checkpoint.exists() &&
            timer.elapsed < const Duration(seconds: 90)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        if (!await checkpoint.exists()) {
          child.kill();
          fail(
            'Pilot child missed checkpoint: ${await output} ${await errors}',
          );
        }
        final childPid = int.parse(await checkpoint.readAsString());
        expect(Process.killPid(childPid, ProcessSignal.sigkill), isTrue);
        expect(await child.exitCode, isNot(0));
      } finally {
        child.kill();
      }
      for (var attempt = 0; attempt < 2; attempt++) {
        final lease = await gate.acquire(
          exclusive: true,
          timeout: Duration.zero,
        ) as ExclusiveAdmission;
        final owner = await prepare(lease);
        expect(
          fresh
              ? await owner.initializeFresh()
              : await owner.importLegacy(
                  LegacySource(File('${directory.path}/legacy.sqlite'), 16),
                ),
          isA<Ok>(),
        );
        expect(await owner.close(), isA<Ok>());
        await lease.close();
      }
      await verify(fresh: fresh);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  test('stored mempool.space/testnet default switches while custom stays set', () async {
    final db = sqlite3.open('${directory.path}/legacy.sqlite');
    db.execute(legacyServersSchema);
    db.execute(legacySettingsSchema);
    db.execute(
      "INSERT INTO mempool_servers VALUES ('mempool.space/testnet',1,0,0,1)",
    );
    db.execute("INSERT INTO mempool_servers VALUES ('custom.example',1,0,1,0)");
    db.execute(
      "INSERT INTO mempool_servers VALUES ('mempool.bullbitcoin.com',0,0,0,1)",
    );
    db.userVersion = 16;
    db.close();
    final ex = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    final owner = await prepare(ex);
    expect(
      await owner.importLegacy(
        LegacySource(File('${directory.path}/legacy.sqlite'), 16),
      ),
      isA<Ok>(),
    );
    expect(await owner.close(), isA<Ok>());
    await ex.close();

    final p = MempoolImport(
      file: File('${directory.path}/mempool.sqlite'),
      defaultServers: {
        ...defaults,
        BitcoinNetwork.testnet: MempoolLegacyDefaults.testnetMempoolUrlPath,
      },
      testingKeys: keys,
      retainRuntimeStore: true,
    );
    final rt = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    expect(await p.inspect(rt), isA<Ok>());
    final mempool = (openAdmittedMempool(
      participant: p,
      admission: rt,
      tor: () => throw StateError('unused'),
      torHttp: const TorHttpClientFactory(),
    ) as Ok<Mempool, Failure>).value;
    final sel = (await mempool.servers.fetch(
      network: BitcoinNetwork.testnet,
    ) as Ok<MempoolServerSelection, Failure>).value;
    expect(sel.defaultServer.url, 'hashcover.space');
    expect(sel.customServer?.url, 'custom.example');
    expect(sel.customServer?.enableSsl, isFalse);
    final main = (await mempool.servers.fetch(
      network: BitcoinNetwork.mainnet,
    ) as Ok<MempoolServerSelection, Failure>).value;
    expect(main.defaultServer.url, 'mempool.bullbitcoin.com');
    await rt.close();
  });
}
