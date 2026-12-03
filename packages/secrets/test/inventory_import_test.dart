import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/migration.dart';
import 'package:secrets/src/data/fss_datasource.dart';
import 'package:secrets/src/data/inventory_import.dart'
    show importedWithAccessReceipt, reconcileInventoryAccess;
import 'package:secrets/src/data/inventory_store.dart';
import 'package:secrets/src/data/owner_keychain.dart';
import 'package:secrets/src/domain/database_open_failure.dart';
import 'package:secrets/storage.dart';
import 'package:secrets/testing.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late NativeFileGate gate;
  late SecretsImport participant;
  late File destination;
  late File source;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('inventory-import-');
    gate = NativeFileGate(File('${directory.path}/admission'));
    destination = File('${directory.path}/inventory.sqlite');
    source = File('${directory.path}/legacy.sqlite');
    participant = SecretsImport(file: destination);
    FakeSecureStoragePlatform().install();
  });

  tearDown(() async {
    await LifecycleAdmission.retryQuarantined();
    await directory.delete(recursive: true);
  });

  Future<ExclusiveAdmission> exclusive() async =>
      await gate.acquire(exclusive: true, timeout: Duration.zero)
          as ExclusiveAdmission;

  Future<RuntimeAdmission> runtime() async =>
      await gate.acquire(exclusive: false, timeout: Duration.zero)
          as RuntimeAdmission;

  Future<PreparedOwner> prepare(
    ExclusiveAdmission admission,
    OwnerOrigin origin,
  ) async {
    final opened = await participant.prepare(admission, origin);
    expect(opened, isA<Ok<PreparedOwner, LegacyImportFailure>>());
    return (opened as Ok<PreparedOwner, LegacyImportFailure>).value;
  }

  Future<void> writeReceipt(
    LifecycleAdmission admission,
    String receipt,
  ) async {
    final opened = await InventoryStore.open(
      destination,
      admission,
      existing: true,
    );
    final store = (opened as Ok<InventoryStore, DatabaseOpenFailure>).value;
    try {
      await store.database.customStatement(
        'UPDATE access_state SET import_receipt = ?',
        [receipt],
      );
    } finally {
      await store.close();
    }
  }

  Future<void> admitBeforeCatalog(OwnerOrigin origin) async {
    final admission = await exclusive();
    try {
      final owner = await prepare(admission, origin);
      final receipt = switch (origin) {
        OwnerOrigin.legacy => 'split-v1/secrets',
        OwnerOrigin.fresh => 'fresh-v1/secrets',
      };
      _expectOk(
        await (origin == OwnerOrigin.legacy
            ? owner.importLegacy(LegacySource(source, 16))
            : owner.initializeFresh()),
      );
      _expectOk(await owner.close());
      await writeReceipt(admission, receipt);
    } finally {
      await admission.close();
    }
  }

  // A source that holds a wallet row but admits none must still carry the
  // legacy access protection: the keychain is the only place it lives.
  Future<void> expectImportedAccessPreserved(
    List<_SourceWallet> wallets,
  ) async {
    _createSource(source, wallets: wallets);
    final keychain = OwnerKeychain();
    final pin = Random.secure().nextInt(100000000).toString().padLeft(8, '0');
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    final epoch = deadline.millisecondsSinceEpoch.toString();
    _expectOk(await keychain.write(OwnerKey.pin, pin));
    _expectOk(await keychain.write(OwnerKey.attempts, '2'));
    _expectOk(await keychain.write(OwnerKey.lockedUntil, epoch));

    final migration = await exclusive();
    try {
      final owner = await prepare(migration, OwnerOrigin.legacy);
      _expectOk(await owner.importLegacy(LegacySource(source, 16)));
      _expectOk(await owner.close());
    } finally {
      await migration.close();
    }

    final admission = await runtime();
    try {
      Future<SecretsInventory> open() async => (await SecretsInventory.open(
        authority: SessionAuthority(),
        file: destination,
        admission: admission,
      ) as Ok<SecretsInventory, DatabaseOpenFailure>).value;

      Future<void> expectStoredAccess(SecretsInventory inventory) async {
        final status = await inventory.accessStatus();
        expect(status.fold((value) => value.failedAttempts, (_) => -1), 2);
        expect(
          status.fold(
            (value) => value.lockedUntil?.millisecondsSinceEpoch,
            (_) => null,
          ),
          deadline.millisecondsSinceEpoch,
        );
        expect(
          (await inventory.isProtected()).fold((value) => value, (_) => null),
          isTrue,
        );
      }

      final first = await open();
      await expectStoredAccess(first);
      expect(await first.listWallets(), isA<Err>());
      await first.close();

      final reopened = await open();
      // Access survives reopening the inventory, not only the import.
      await expectStoredAccess(reopened);
      expect(
        (await reopened.unlock('${pin}0'))
            .fold((attempt) => attempt.accepted, (_) => true),
        isFalse,
      );
      expect(
        (await reopened.unlock(pin))
            .fold((attempt) => attempt.accepted, (_) => false),
        isTrue,
      );
      expect(
        (await reopened.listWallets()).fold(
          (wallets) => wallets.isEmpty,
          (_) => false,
        ),
        isTrue,
      );
      await reopened.close();
    } finally {
      await admission.close();
    }

    expect(
      (await keychain.read(OwnerKey.pin))
          .fold((value) => value == pin, (_) => false),
      isTrue,
    );
    expect(
      (await keychain.read(OwnerKey.attempts))
          .fold((value) => value == '2', (_) => false),
      isTrue,
    );
    expect(
      (await keychain.read(OwnerKey.lockedUntil))
          .fold((value) => value == epoch, (_) => false),
      isTrue,
    );
  }

  test('copies raw definitions and parent paths exactly once', () async {
    _createSource(source);
    final admission = await exclusive();
    try {
      final owner = await prepare(admission, OwnerOrigin.legacy);
      expect(await owner.importLegacy(LegacySource(source, 16)), isA<Ok>());
      expect(await owner.importLegacy(LegacySource(source, 16)), isA<Ok>());
      expect(await owner.close(), isA<Ok>());
    } finally {
      await admission.close();
    }
    final shared = await runtime();
    try {
      final opened = await InventoryStore.open(
        destination,
        shared,
        existing: true,
      );
      final store = (opened as Ok<InventoryStore, DatabaseOpenFailure>).value;
      final rows = await store.database
          .customSelect('SELECT * FROM wallets ORDER BY id')
          .get();
      expect(rows.map((row) => row.data['id']), [
        _hardwareWalletId,
        _localWalletId,
      ]);
      expect(rows.map((row) => row.data['secret_fingerprint']), [
        null,
        'owner',
      ]);
      expect(rows.map((row) => row.data['label']), ['', null]);
      // The stored network text is copied verbatim, never normalized.
      expect(rows.map((row) => row.data['network']), [
        'bitcoinMainnet',
        'bitcoinMainnet',
      ]);
      expect(rows.map((row) => row.data['xpub']), [
        'xpub-marker',
        'xpub-marker',
      ]);
      expect(rows.last.data['external_descriptor'], 'exact-external-marker');
      expect(rows.last.data['birthday'], '2026-11-21T10:23:17.000Z');
      final derivations = await store.database
          .customSelect('SELECT * FROM derivations')
          .get();
      expect(derivations.single.data['parent_fingerprint'], 'orphan-parent');
      expect(derivations.single.data['path'], "128169'/16'/7'");
      expect(derivations.single.data['status'], 'revoked');
      final members = await store.database
          .customSelect('SELECT member FROM view_members ORDER BY member')
          .get();
      expect(members.map((row) => row.data['member']), [
        'secret:orphan-parent',
        'secret:owner',
        'wallet:$_hardwareWalletId',
      ]);
      expect(
        await store.database.select(store.database.credentials).get(),
        isEmpty,
      );
      await store.close();
      expect(
        await participant.inspect(shared),
        isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
          (result) => result.value,
          'committed import receipt',
          OwnerReadiness.imported,
        ),
      );
      expect(await source.exists(), isTrue);
    } finally {
      await shared.close();
    }
  });

  test(
    'imports only admitted mainnet wallets and keeps every derivation',
    () async {
      const admitted = 'wpkh([73c5da0a/84h/0h/0h])xpubAdmitted/0/*';
      const anomaly = 'wpkh([73c5da0a/84h/0h/0h])tpubAnomaly/0/*';
      const testnet = 'wpkh([73c5da0a/84h/1h/0h])tpubTestnet/0/*';
      const regtest = 'wpkh([73c5da0a/84h/1h/0h]):regtest';
      const unresolved = 'legacy-wallet-without-origin';
      const contradictory = 'wpkh([73c5da0a/84h/0h/0h])xpubContradiction/0/*';
      _createSource(
        source,
        wallets: const [
          _SourceWallet(
            id: admitted,
            masterFingerprint: 'admitted-owner',
            signer: 'local',
            network: 'bitcoinMainnet',
            xpub: 'xpubAdmitted',
            externalDescriptor: 'admitted-external',
            internalDescriptor: 'admitted-internal',
            label: 'Admitted',
            birthday: '2026-11-21T10:23:17.000Z',
            isDefault: 1,
          ),
          // The published admission decision keeps a 0h mainnet row carrying a
          // testnet key prefix: it is copied verbatim, not repaired.
          _SourceWallet(
            id: anomaly,
            masterFingerprint: 'anomaly-owner',
            signer: 'remote',
            network: 'bitcoinMainnet',
            xpub: 'tpubAnomaly',
            label: '',
          ),
          _SourceWallet(
            id: testnet,
            masterFingerprint: 'testnet-owner',
            signer: 'local',
            network: 'bitcoinTestnet',
            xpub: 'tpubTestnet',
          ),
          _SourceWallet(
            id: regtest,
            masterFingerprint: 'regtest-owner',
            signer: 'local',
            network: 'bitcoinRegtest',
            xpub: 'tpubRegtest',
          ),
          _SourceWallet(
            id: unresolved,
            masterFingerprint: 'unresolved-owner',
            signer: 'local',
            network: 'bitcoinMainnet',
            xpub: 'xpubUnresolved',
          ),
          _SourceWallet(
            id: contradictory,
            masterFingerprint: 'contradictory-owner',
            signer: 'local',
            network: 'bitcoinTestnet',
            xpub: 'xpubContradiction',
          ),
        ],
        extraDerivations: const [
          _SourceDerivation(
            parentFingerprint: 'admitted-owner',
            path: "128169'/16'/8'",
            application: 'hex',
            status: 'revoked',
            alias: 'shared',
          ),
        ],
      );
      final before = await source.readAsBytes();
      final storedSecret = Fingerprint('0f1e2d3c');
      FakeSecureStoragePlatform(
        entries: {
          FlutterSecureStorageDatasource.keyForSecret(storedSecret):
              'unreadable',
        },
      ).install();

      final migration = await exclusive();
      try {
        final owner = await prepare(migration, OwnerOrigin.legacy);
        _expectOk(await owner.importLegacy(LegacySource(source, 16)));
        _expectOk(await owner.close());
      } finally {
        await migration.close();
      }

      final shared = await runtime();
      try {
        final opened = await InventoryStore.open(
          destination,
          shared,
          existing: true,
        );
        final store = (opened as Ok<InventoryStore, DatabaseOpenFailure>).value;
        try {
          final wallets = await store.database
              .customSelect('SELECT * FROM wallets ORDER BY id')
              .get();
          expect(wallets.map((row) => row.data['id']), [anomaly, admitted]);

          final legacy = sqlite3.open(source.path, mode: OpenMode.readOnly);
          try {
            final expected = legacy.select(
              'SELECT id, CASE WHEN signer = \'local\' '
              'THEN master_fingerprint END, '
              'master_fingerprint, signer, network, xpub, '
              'external_public_descriptor, internal_public_descriptor, '
              'label, birthday, is_default FROM wallet_metadatas '
              'WHERE id IN (?, ?) ORDER BY id',
              [anomaly, admitted],
            );
            expect(wallets.length, expected.length);
            for (var index = 0; index < expected.length; index++) {
              expect(
                wallets[index].data.values,
                expected[index].values.toList(),
              );
            }
          } finally {
            legacy.close();
          }

          final derivations = await store.database
              .customSelect(
                'SELECT * FROM derivations '
                'ORDER BY parent_fingerprint, path',
              )
              .get();
          expect(derivations.map((row) => row.data['parent_fingerprint']), [
            'admitted-owner',
            'orphan-parent',
          ]);
          expect(derivations.map((row) => row.data['path']), [
            "128169'/16'/8'",
            "128169'/16'/7'",
          ]);
          expect(derivations.map((row) => row.data['application']), [
            'hex',
            'hex',
          ]);
          expect(derivations.map((row) => row.data['status']), [
            'revoked',
            'revoked',
          ]);

          final members = await store.database
              .customSelect('SELECT member FROM view_members ORDER BY member')
              .get();
          // An admitted local wallet is a secret member under its
          // fingerprint; only the remote one is a wallet member.
          expect(members.map((row) => row.data['member']), [
            'secret:0f1e2d3c',
            'secret:admitted-owner',
            'secret:orphan-parent',
            'wallet:$anomaly',
          ]);
          for (final omitted in {
            testnet: 'testnet-owner',
            regtest: 'regtest-owner',
            unresolved: 'unresolved-owner',
            contradictory: 'contradictory-owner',
          }.entries) {
            expect(
              members.map((row) => row.data['member']),
              isNot(contains('wallet:${omitted.key}')),
            );
            expect(
              members.map((row) => row.data['member']),
              isNot(contains('secret:${omitted.value}')),
            );
          }

          final credentials = await store.database
              .select(store.database.credentials)
              .get();
          expect(credentials, isEmpty);
        } finally {
          await store.close();
        }
      } finally {
        await shared.close();
      }
      expect(await source.readAsBytes(), before);
    },
  );

  test(
    'a source without admitted wallets keeps its derivations and secrets',
    () async {
      _createSource(
        source,
        wallets: const [
          _SourceWallet(
            id: 'wpkh([73c5da0a/84h/1h/0h])tpubOnlyTestnet/0/*',
            masterFingerprint: 'testnet-owner',
            signer: 'local',
            network: 'bitcoinTestnet',
            xpub: 'tpubOnlyTestnet',
          ),
          _SourceWallet(
            id: 'pkh([73c5da0a/44h/1h/0h])upubOnlyRegtest/0/*:regtest',
            masterFingerprint: 'regtest-owner',
            signer: 'local',
            network: 'bitcoinRegtest',
            xpub: 'upubOnlyRegtest',
          ),
        ],
      );
      final before = await source.readAsBytes();
      final storedSecret = Fingerprint('0f1e2d3d');
      FakeSecureStoragePlatform(
        entries: {
          FlutterSecureStorageDatasource.keyForSecret(storedSecret):
              'unreadable',
        },
      ).install();

      final migration = await exclusive();
      try {
        final owner = await prepare(migration, OwnerOrigin.legacy);
        _expectOk(await owner.importLegacy(LegacySource(source, 16)));
        _expectOk(await owner.close());
      } finally {
        await migration.close();
      }

      final shared = await runtime();
      try {
        final opened = await InventoryStore.open(
          destination,
          shared,
          existing: true,
        );
        final store = (opened as Ok<InventoryStore, DatabaseOpenFailure>).value;
        try {
          expect(
            await store.database.select(store.database.wallets).get(),
            isEmpty,
          );
          final derivations = await store.database
              .customSelect('SELECT * FROM derivations')
              .get();
          expect(
            derivations.single.data['parent_fingerprint'],
            'orphan-parent',
          );
          expect(derivations.single.data['path'], "128169'/16'/7'");
          final members = await store.database
              .customSelect('SELECT member FROM view_members ORDER BY member')
              .get();
          expect(members.map((row) => row.data['member']), [
            'secret:0f1e2d3d',
            'secret:orphan-parent',
          ]);
        } finally {
          await store.close();
        }
      } finally {
        await shared.close();
      }
      expect(await source.readAsBytes(), before);
      final admission = await runtime();
      try {
        expect(
          await participant.inspect(admission),
          isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
            (result) => result.value,
            'committed import receipt',
            OwnerReadiness.imported,
          ),
        );
      } finally {
        await admission.close();
      }
    },
  );

  test('a failed import rolls back all projections and can retry', () async {
    _createSource(source, includeDerivations: false);
    final admission = await exclusive();
    try {
      final owner = await prepare(admission, OwnerOrigin.legacy);
      expect(await owner.importLegacy(LegacySource(source, 16)), isA<Err>());
      expect(
        await owner.receipt(),
        isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
          (result) => result.value,
          'readiness after failure',
          OwnerReadiness.pending,
        ),
      );
      final legacy = sqlite3.open(source.path);
      try {
        _writeDerivations(legacy);
      } finally {
        legacy.close();
      }
      // The importer refuses a pending destination containing committed rows.
      // A successful retry therefore also proves the first copy rolled back.
      expect(await owner.importLegacy(LegacySource(source, 16)), isA<Ok>());
      expect(await owner.close(), isA<Ok>());
    } finally {
      await admission.close();
    }
  });

  test('refuses an import receipt if the persisted cooldown differs', () async {
    _createSource(source);
    final keychain = OwnerKeychain();
    final deadline = DateTime.now().add(const Duration(minutes: 1));
    final epoch = deadline.millisecondsSinceEpoch.toString();
    expect(await keychain.write(OwnerKey.attempts, '4'), isA<Ok>());
    expect(await keychain.write(OwnerKey.lockedUntil, epoch), isA<Ok>());
    final admission = await exclusive();
    try {
      final opened = await InventoryStore.open(
        destination,
        admission,
        existing: false,
      );
      final store = (opened as Ok<InventoryStore, DatabaseOpenFailure>).value;
      await store.database.customStatement('''
        CREATE TRIGGER mutate_cooldown AFTER INSERT ON access_state
        BEGIN
          UPDATE access_state SET locked_until = NULL;
        END
      ''');
      await store.close();

      final owner = await prepare(admission, OwnerOrigin.legacy);
      expect(
        await owner.importLegacy(LegacySource(source, 16)),
        isA<Err<void, LegacyImportFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<LegacyImportVerificationFailed>(),
        ),
      );
      expect(
        await owner.receipt(),
        isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
          (result) => result.value,
          'readiness',
          OwnerReadiness.pending,
        ),
      );
      expect(await owner.close(), isA<Ok>());
      expect(
        (await keychain.read(OwnerKey.lockedUntil))
            .fold((value) => value == epoch, (_) => false),
        isTrue,
      );
    } finally {
      await admission.close();
    }
  });

  test('a migrated credential keeps the view locked after restart', () async {
    _createSource(source);
    final keychain = OwnerKeychain();
    final candidate = Random.secure()
        .nextInt(100000000)
        .toString()
        .padLeft(8, '0');
    expect(await keychain.write(OwnerKey.pin, candidate), isA<Ok>());

    final migration = await exclusive();
    try {
      final owner = await prepare(migration, OwnerOrigin.legacy);
      expect(await owner.importLegacy(LegacySource(source, 16)), isA<Ok>());
      expect(await owner.close(), isA<Ok>());
    } finally {
      await migration.close();
    }
    expect(
      (await keychain.read(OwnerKey.pin))
          .fold((value) => value == candidate, (_) => false),
      isTrue,
    );

    final resumed = await runtime();
    try {
      final opened = await SecretsInventory.open(
        authority: SessionAuthority(),
        file: destination,
        admission: resumed,
      );
      final inventory =
          (opened as Ok<SecretsInventory, DatabaseOpenFailure>).value;
      expect(await inventory.resumeUnprotected(), isA<Err>());
      final wrong = await inventory.unlock('${candidate}0');
      expect(wrong.fold((attempt) => attempt.accepted, (_) => true), isFalse);
      expect(await inventory.listWallets(), isA<Err>());
      final correct = await inventory.unlock(candidate);
      expect(correct.fold((attempt) => attempt.accepted, (_) => false), isTrue);
      expect(await inventory.listWallets(), isA<Ok>());
    } finally {
      await resumed.close();
    }
  });

  test('a testnet-only source imports access without wallets', () async {
    await expectImportedAccessPreserved(const [
      _SourceWallet(
        id: 'wpkh([73c5da0a/84h/1h/0h])tpubOnlyTestnet/0/*',
        masterFingerprint: 'testnet-owner',
        signer: 'local',
        network: 'bitcoinTestnet',
        xpub: 'tpubOnlyTestnet',
      ),
      _SourceWallet(
        id: 'pkh([73c5da0a/44h/1h/0h])upubOnlyTestnet/0/*',
        masterFingerprint: 'testnet-owner-two',
        signer: 'local',
        network: 'bitcoinTestnet',
        xpub: 'upubOnlyTestnet',
      ),
    ]);
  });

  test('a quarantine-only source imports access without wallets', () async {
    await expectImportedAccessPreserved(const [
      _SourceWallet(
        id: 'legacy-wallet-without-origin',
        masterFingerprint: 'quarantined-owner',
        signer: 'local',
        network: 'bitcoinMainnet',
        xpub: 'xpubQuarantined',
      ),
      _SourceWallet(
        id: 'wpkh([73c5da0a/84h/0h/0h])xpubContradiction/0/*',
        masterFingerprint: 'quarantined-owner-two',
        signer: 'local',
        network: 'bitcoinTestnet',
        xpub: 'xpubContradiction',
      ),
    ]);
  });

  test(
    'an admitted inventory picks up a PIN subsequently set by Access',
    () async {
      _createSource(source);
      await admitBeforeCatalog(OwnerOrigin.legacy);

      final pin = Random.secure().nextInt(100000000).toString().padLeft(8, '0');
      final keychain = OwnerKeychain();
      _expectOk(await keychain.write(OwnerKey.pin, pin));
      _expectOk(await keychain.write(OwnerKey.attempts, '2'));

      final admission = await runtime();
      try {
        Future<SecretsInventory> open() async => (await SecretsInventory.open(
          authority: SessionAuthority(),
          file: destination,
          admission: admission,
        ) as Ok<SecretsInventory, DatabaseOpenFailure>).value;

        final inventory = await open();
        expect(
          (await inventory.isProtected()).fold((v) => v, (_) => null),
          isTrue,
        );
        expect(await inventory.listWallets(), isA<Err>());
        expect(await inventory.resumeUnprotected(), isA<Err>());
        expect(
          (await inventory.accessStatus()).fold(
            (v) => v.failedAttempts,
            (_) => -1,
          ),
          2,
        );
        expect(
          (await inventory.unlock('${pin}0'))
              .fold((v) => v.accepted, (_) => null),
          isFalse,
        );
        expect(
          (await inventory.unlock(pin)).fold((v) => v.accepted, (_) => null),
          isTrue,
        );
        _expectOk(await inventory.removeCredential());
        await inventory.close();

        final reopened = await open();
        expect(
          (await reopened.isProtected()).fold((v) => v, (_) => null),
          isFalse,
        );
        expect(await reopened.listWallets(), isA<Ok>());
        expect(
          (await keychain.read(OwnerKey.pin))
              .fold((v) => v == pin, (_) => false),
          isTrue,
        );
      } finally {
        await admission.close();
      }
    },
  );

  test('a prior fresh admission picks up a PIN and a later cooldown', () async {
    await admitBeforeCatalog(OwnerOrigin.fresh);
    final keychain = OwnerKeychain();
    final pin = Random.secure().nextInt(100000000).toString().padLeft(8, '0');
    final deadline = DateTime.now().add(const Duration(minutes: 1));
    _expectOk(await keychain.write(OwnerKey.pin, pin));
    _expectOk(await keychain.write(OwnerKey.attempts, '4'));
    _expectOk(
      await keychain.write(
        OwnerKey.lockedUntil,
        deadline.millisecondsSinceEpoch.toString(),
      ),
    );
    final admission = await runtime();
    try {
      final opened = await SecretsInventory.open(
        authority: SessionAuthority(),
        file: destination,
        admission: admission,
      );
      final inventory =
          (opened as Ok<SecretsInventory, DatabaseOpenFailure>).value;
      final status = await inventory.accessStatus();
      expect(status.fold((v) => v.failedAttempts, (_) => -1), 4);
      expect(
        status.fold((v) => v.lockedUntil?.millisecondsSinceEpoch, (_) => null),
        deadline.millisecondsSinceEpoch,
      );
      expect(
        (await inventory.unlock(pin)).fold((v) => v.accepted, (_) => null),
        isFalse,
      );
      expect(await inventory.listWallets(), isA<Err>());
    } finally {
      await admission.close();
    }
  });

  test('a native PIN survives a stale keychain on a fresh receipt', () async {
    await admitBeforeCatalog(OwnerOrigin.fresh);
    final pin = Random.secure().nextInt(100000000).toString().padLeft(8, '0');
    final admission = await runtime();
    try {
      Future<SecretsInventory> open() async => (await SecretsInventory.open(
        authority: SessionAuthority(),
        file: destination,
        admission: admission,
      ) as Ok<SecretsInventory, DatabaseOpenFailure>).value;
      final inventory = await open();
      _expectOk(await inventory.setCredential(pin));
      await inventory.close();
      await writeReceipt(admission, 'fresh-v1/secrets');
      _expectOk(await OwnerKeychain().write(OwnerKey.pin, '${pin}0'));

      final reopened = await open();
      expect(await reopened.listWallets(), isA<Err>());
      expect(
        (await reopened.unlock(pin)).fold((v) => v.accepted, (_) => null),
        isTrue,
      );
    } finally {
      await admission.close();
    }
  });

  test(
    'the initial view retains a stored secret without wallet usage',
    () async {
      _createSource(source);
      final orphan = Fingerprint('abcdef01');
      FakeSecureStoragePlatform(
        entries: {
          FlutterSecureStorageDatasource.keyForSecret(orphan): 'unreadable',
        },
      ).install();
      final migration = await exclusive();
      try {
        final owner = await prepare(migration, OwnerOrigin.legacy);
        expect(await owner.importLegacy(LegacySource(source, 16)), isA<Ok>());
        expect(await owner.close(), isA<Ok>());
      } finally {
        await migration.close();
      }

      final resumed = await runtime();
      try {
        final opened = await InventoryStore.open(
          destination,
          resumed,
          existing: true,
        );
        final store = (opened as Ok<InventoryStore, DatabaseOpenFailure>).value;
        final members = await store.database
            .select(store.database.viewMembers)
            .get();
        expect(
          members.map((row) => (row.viewId, row.member)),
          contains(('all', 'secret:${orphan.hex}')),
        );
      } finally {
        await resumed.close();
      }
    },
  );

  group('inspecting an admitted inventory reports why it cannot be read', () {
    late FakeSecureStoragePlatform keychain;

    setUp(() async {
      keychain = FakeSecureStoragePlatform()..install();
      await admitBeforeCatalog(OwnerOrigin.fresh);
    });

    Future<Result<OwnerReadiness, LegacyImportFailure>> inspect() async {
      final admission = await runtime();
      try {
        return await participant.inspect(admission);
      } finally {
        await admission.close();
      }
    }

    Matcher failure(LegacyOwnerFailureCause cause) =>
        isA<Err<OwnerReadiness, LegacyImportFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<LegacyOwnerFailure>()
              .having((f) => f.ownerId, 'ownerId', 'secrets')
              .having((f) => f.cause, 'cause', cause),
        );

    test('a readable inventory still inspects as initialized', () async {
      expect(
        await inspect(),
        isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
          (result) => result.value,
          'readiness',
          OwnerReadiness.initialized,
        ),
      );
    });

    test('a truncated file is unreadable and is left untouched', () async {
      final bytes = await destination.readAsBytes();
      final truncated = bytes.sublist(0, bytes.length ~/ 2);
      await destination.writeAsBytes(truncated);
      expect(await inspect(), failure(LegacyOwnerFailureCause.unreadable));
      expect(await destination.readAsBytes(), truncated);
    });

    test('a locked keystore is not a lost inventory', () async {
      keychain.locked = true;
      final result = await inspect();
      expect(result, failure(LegacyOwnerFailureCause.keystoreLocked));
      expect(
        ((result as Err<OwnerReadiness, LegacyImportFailure>).failure
                as LegacyOwnerFailure)
            .ownerDataLost,
        isFalse,
      );
    });

    test('a missing database key is a lost key', () async {
      keychain.entries.clear();
      expect(await inspect(), failure(LegacyOwnerFailureCause.keyLost));
    });

    test('a newer schema is unsupported, not lost', () async {
      final admission = await runtime();
      try {
        final opened = await InventoryStore.open(
          destination,
          admission,
          existing: true,
        );
        final store = (opened as Ok<InventoryStore, DatabaseOpenFailure>).value;
        try {
          await store.database.customStatement('PRAGMA user_version = 2');
        } finally {
          await store.close();
        }
      } finally {
        await admission.close();
      }
      final result = await inspect();
      expect(result, failure(LegacyOwnerFailureCause.unsupportedSchema));
      expect(
        ((result as Err<OwnerReadiness, LegacyImportFailure>).failure
                as LegacyOwnerFailure)
            .ownerDataLost,
        isFalse,
      );
    });
  });

  test('an unreadable file before admission is not reported as lost', () async {
    await destination.writeAsBytes(List.filled(4096, 7));
    final admission = await exclusive();
    try {
      final opened = await participant.prepare(admission, OwnerOrigin.fresh);
      expect(
        opened,
        isA<Err<PreparedOwner, LegacyImportFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<LegacyImportUnavailable>(),
        ),
      );
    } finally {
      await admission.close();
    }
    expect(await destination.readAsBytes(), List.filled(4096, 7));
  });

  test('fresh initialization has a distinct receipt and no source', () async {
    final admission = await exclusive();
    try {
      final owner = await prepare(admission, OwnerOrigin.fresh);
      expect(await owner.initializeFresh(), isA<Ok>());
      expect(await owner.initializeFresh(), isA<Ok>());
      expect(
        await owner.receipt(),
        isA<Ok<OwnerReadiness, LegacyImportFailure>>().having(
          (result) => result.value,
          'fresh receipt',
          OwnerReadiness.initialized,
        ),
      );
      expect(await owner.close(), isA<Ok>());
      expect(await source.exists(), isFalse);
    } finally {
      await admission.close();
    }
  });

  test('fresh initialization ignores orphaned access keys', () async {
    final keychain = OwnerKeychain();
    final pin = Random.secure().nextInt(100000000).toString();
    _expectOk(await keychain.write(OwnerKey.pin, pin));
    _expectOk(await keychain.write(OwnerKey.attempts, '5'));
    final exclusiveAdmission = await exclusive();
    try {
      final owner = await prepare(exclusiveAdmission, OwnerOrigin.fresh);
      _expectOk(await owner.initializeFresh());
      _expectOk(await owner.close());
    } finally {
      await exclusiveAdmission.close();
    }
    final admission = await runtime();
    try {
      final opened = await SecretsInventory.open(
        authority: SessionAuthority(),
        file: destination,
        admission: admission,
      );
      final inventory =
          (opened as Ok<SecretsInventory, DatabaseOpenFailure>).value;
      expect(
        (await inventory.isProtected()).fold((value) => value, (_) => true),
        isFalse,
      );
      expect(
        (await inventory.accessStatus()).fold(
          (value) => value.failedAttempts,
          (_) => -1,
        ),
        0,
      );
      expect(
        (await inventory.listWallets()).fold(
          (value) => value.isEmpty,
          (_) => false,
        ),
        isTrue,
      );
    } finally {
      await admission.close();
    }
    expect(
      (await keychain.read(OwnerKey.pin))
          .fold((value) => value == pin, (_) => false),
      isTrue,
    );
  });

  test(
    'an empty source imports no access but keeps the access receipt',
    () async {
      _createSource(source, wallets: const []);
      final before = await source.readAsBytes();
      final keychain = OwnerKeychain();
      final pin = Random.secure().nextInt(100000000).toString().padLeft(8, '0');
      final deadline = DateTime.now().add(const Duration(minutes: 5));
      final epoch = deadline.millisecondsSinceEpoch.toString();
      _expectOk(await keychain.write(OwnerKey.pin, pin));
      _expectOk(await keychain.write(OwnerKey.attempts, '3'));
      _expectOk(await keychain.write(OwnerKey.lockedUntil, epoch));

      final migration = await exclusive();
      try {
        final owner = await prepare(migration, OwnerOrigin.legacy);
        _expectOk(await owner.importLegacy(LegacySource(source, 16)));
        _expectOk(await owner.close());
      } finally {
        await migration.close();
      }

      final admission = await runtime();
      try {
        final opened = await InventoryStore.open(
          destination,
          admission,
          existing: true,
        );
        final store = (opened as Ok<InventoryStore, DatabaseOpenFailure>).value;
        try {
          expect(
            await store.database.select(store.database.wallets).get(),
            isEmpty,
          );
          expect(
            (await store.database.select(store.database.derivations).get()).map(
              (row) => row.parentFingerprint,
            ),
            ['orphan-parent'],
          );
          // No wallet row means no access protection is imported, but the
          // access-v2 receipt still attests that the source-wallet access
          // policy was evaluated. It must not read as "reconcile the surviving
          // keychain" and pull the stale PIN back in.
          final state = await store.database
              .select(store.database.accessState)
              .getSingle();
          expect(state.importReceipt, importedWithAccessReceipt);
          expect(state.failedAttempts, 0);
          expect(state.lockedUntil, isNull);
          expect(
            (await store.database.select(store.database.views).getSingle())
                .credentialId,
            isNull,
          );
          expect(
            await store.database.select(store.database.credentials).get(),
            isEmpty,
          );

          _expectOk(await reconcileInventoryAccess(store.database));

          final reconciled = await store.database
              .select(store.database.accessState)
              .getSingle();
          expect(reconciled.importReceipt, importedWithAccessReceipt);
          expect(reconciled.failedAttempts, 0);
          expect(reconciled.lockedUntil, isNull);
          expect(
            (await store.database.select(store.database.views).getSingle())
                .credentialId,
            isNull,
          );
          expect(
            await store.database.select(store.database.credentials).get(),
            isEmpty,
          );
        } finally {
          await store.close();
        }

        final inventory = (await SecretsInventory.open(
          authority: SessionAuthority(),
          file: destination,
          admission: admission,
        ) as Ok<SecretsInventory, DatabaseOpenFailure>).value;
        try {
          expect(
            (await inventory.isProtected()).fold((value) => value, (_) => true),
            isFalse,
          );
          final status = await inventory.accessStatus();
          expect(status.fold((value) => value.failedAttempts, (_) => -1), 0);
          expect(
            status.fold((value) => value.lockedUntil, (_) => null),
            isNull,
          );
          expect(
            (await inventory.listWallets()).fold(
              (wallets) => wallets.isEmpty,
              (_) => false,
            ),
            isTrue,
          );
        } finally {
          await inventory.close();
        }
      } finally {
        await admission.close();
      }

      // The stale keychain survives untouched and the source is unchanged.
      expect(
        (await keychain.read(OwnerKey.pin))
            .fold((value) => value == pin, (_) => false),
        isTrue,
      );
      expect(
        (await keychain.read(OwnerKey.attempts))
            .fold((value) => value == '3', (_) => false),
        isTrue,
      );
      expect(
        (await keychain.read(OwnerKey.lockedUntil))
            .fold((value) => value == epoch, (_) => false),
        isTrue,
      );
      expect(await source.readAsBytes(), before);
    },
  );

  test(
    'a malformed seed key does not prevent import after a failed read',
    () async {
      _createSource(source);
      final storage = _InventoryReadFailure()..install();
      final admission = await exclusive();
      try {
        final owner = await prepare(admission, OwnerOrigin.legacy);
        final legacy = LegacySource(source, 16);
        expect(
          await owner.importLegacy(legacy),
          isA<Err<void, LegacyImportFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<LegacyImportUnavailable>(),
          ),
        );
        expect(
          (await owner.receipt()).fold((value) => value, (_) => null),
          OwnerReadiness.pending,
        );
        storage.failed = false;
        _expectOk(await owner.importLegacy(legacy));
        expect(
          (await owner.receipt()).fold((value) => value, (_) => null),
          OwnerReadiness.imported,
        );
        _expectOk(await owner.close());
      } finally {
        await admission.close();
      }
    },
  );
}

void _expectOk(Result<void, Failure> result) => expect(result, isA<Ok>());

final class _InventoryReadFailure extends FakeSecureStoragePlatform {
  bool failed = true;

  _InventoryReadFailure() : super(entries: {'seed_invalid': 'unreadable'});

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async {
    if (failed) throw PlatformException(code: 'inventory-unavailable');
    return super.readAll(options: options);
  }
}

const _localWalletId = 'wpkh([73c5da0a/84h/0h/0h])xpubLocal/0/*';
const _hardwareWalletId = 'pkh([73c5da0a/44h/0h/0h])zpubHardware/0/*';

// Unusual raw fields are kept (a non-key xpub, an empty internal descriptor,
// a null and an empty label, a non-midnight birthday). Only the id and the
// stored network decide admission, so both wallets are coherent BTC mainnet.
const _defaultWallets = [
  _SourceWallet(
    id: _localWalletId,
    masterFingerprint: 'owner',
    signer: 'local',
    network: 'bitcoinMainnet',
    xpub: 'xpub-marker',
    externalDescriptor: 'exact-external-marker',
    internalDescriptor: 'internal-marker',
    birthday: '2026-11-21T10:23:17.000Z',
    isDefault: 1,
  ),
  _SourceWallet(
    id: _hardwareWalletId,
    masterFingerprint: 'hardware-owner',
    signer: 'remote',
    network: 'bitcoinMainnet',
    xpub: 'xpub-marker',
    externalDescriptor: 'external-marker',
    internalDescriptor: 'internal-marker',
    label: '',
  ),
];

void _createSource(
  File file, {
  List<_SourceWallet> wallets = _defaultWallets,
  bool includeDerivations = true,
  List<_SourceDerivation> extraDerivations = const [],
}) {
  final legacy = sqlite3.open(file.path);
  try {
    legacy.execute('''
      CREATE TABLE wallet_metadatas (
        id TEXT PRIMARY KEY, master_fingerprint TEXT NOT NULL,
        signer TEXT NOT NULL, network TEXT NOT NULL, xpub TEXT NOT NULL,
        external_public_descriptor TEXT NOT NULL, internal_public_descriptor TEXT NOT NULL,
        label TEXT, birthday TEXT, is_default INTEGER NOT NULL
      );
    ''');
    for (final wallet in wallets) {
      legacy.execute(
        'INSERT INTO wallet_metadatas VALUES (?,?,?,?,?,?,?,?,?,?)',
        [
          wallet.id,
          wallet.masterFingerprint,
          wallet.signer,
          wallet.network,
          wallet.xpub,
          wallet.externalDescriptor,
          wallet.internalDescriptor,
          wallet.label,
          wallet.birthday,
          wallet.isDefault,
        ],
      );
    }
    if (includeDerivations) {
      _writeDerivations(legacy);
      for (final derivation in extraDerivations) {
        legacy.execute('INSERT INTO bip85_derivations VALUES (?,?,?,?,?)', [
          derivation.path,
          derivation.parentFingerprint,
          derivation.application,
          derivation.status,
          derivation.alias,
        ]);
      }
    }
    legacy.userVersion = 16;
  } finally {
    legacy.close();
  }
}

final class _SourceWallet {
  final String id;
  final String masterFingerprint;
  final String signer;
  final String network;
  final String xpub;
  final String externalDescriptor;
  final String internalDescriptor;
  final String? label;
  final String? birthday;
  final int isDefault;

  const _SourceWallet({
    required this.id,
    required this.masterFingerprint,
    required this.signer,
    required this.network,
    required this.xpub,
    this.externalDescriptor = 'external-marker',
    this.internalDescriptor = 'internal-marker',
    this.label,
    this.birthday,
    this.isDefault = 0,
  });
}

final class _SourceDerivation {
  final String parentFingerprint;
  final String path;
  final String application;
  final String status;
  final String? alias;

  const _SourceDerivation({
    required this.parentFingerprint,
    required this.path,
    required this.application,
    required this.status,
    this.alias,
  });
}

void _writeDerivations(Database legacy) {
  legacy.execute('''
    CREATE TABLE bip85_derivations (
      path TEXT PRIMARY KEY, xprv_fingerprint TEXT NOT NULL,
      application TEXT NOT NULL, status TEXT NOT NULL, alias TEXT
    )
  ''');
  legacy.execute('INSERT INTO bip85_derivations VALUES (?,?,?,?,?)', [
    "128169'/16'/7'",
    'orphan-parent',
    'hex',
    'revoked',
    '',
  ]);
}
