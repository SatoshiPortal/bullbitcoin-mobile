import 'dart:convert';
import 'dart:io';

import 'package:bull_payjoin/migration.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:electrum/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/testing.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:preferences/migration.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/migration.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:secrets/testing.dart';
import 'package:signers/storage.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:swaps/migration.dart';

import '../../packages/legacy_storage/test/migrations_test/bull_database/generated/schema_v16.dart'
    as v16;

// The two admitted wallets keep the raw column values the source stored, but
// with real BIP32 public material: an 8-hex master fingerprint, a valid
// account xpub and the paired public descriptors that belong to it. They are
// watch-only (`signer = none`), so no seed or private key exists anywhere. The
// excluded and quarantined rows keep deliberately unusable values: they must
// never be decodable.
const _bitcoinFingerprint = '73c5da0a';
const _liquidFingerprint = 'd2b5406d';
const _bitcoinXpub =
    'xpub6CatWdiZiodmUeTDp8LT5or8nmbKNcuyvz7WyksVFkKB4RHwCD3XyuvPEbvqAQY3rAPshWcMLoP2fMFMKHPJ4ZeZXYVUhLv1VMrjPC7PW6V';
const _liquidXpub =
    'xpub6ASuArnXKPbfEwhqN6e3mwBcDTgzisQN1wXN9BJcM47sSikHjJf3UFHKkNAWbWMiGj7Wf5uMash7SyYq527Hqck2AxYysAA7xmALppuCkwQ';
const _bitcoinExternal =
    'wpkh([$_bitcoinFingerprint/84h/0h/0h]$_bitcoinXpub/0/*)';
const _bitcoinInternal =
    'wpkh([$_bitcoinFingerprint/84h/0h/0h]$_bitcoinXpub/1/*)';
const _liquidExternal =
    'ct(slip77(1111111111111111111111111111111111111111111111111111111111111111),'
    'elwpkh([$_liquidFingerprint/84h/1776h/0h]$_liquidXpub/0/*))';
const _liquidInternal =
    'ct(slip77(1111111111111111111111111111111111111111111111111111111111111111),'
    'elwpkh([$_liquidFingerprint/84h/1776h/0h]$_liquidXpub/1/*))';

// Descriptor-origin wallet ids as the published `wallet_metadatas` stored them.
const _bitcoinWallet = 'wpkh([$_bitcoinFingerprint/84h/0h/0h])';
const _liquidWallet = 'elwpkh([$_liquidFingerprint/84h/1776h/0h])';
const _testnetWallet = 'wpkh([00000002/84h/1h/0h])';
const _regtestWallet = 'wpkh([00000003/84h/1h/0h]):regtest';
const _liquidTestnetWallet = 'elwpkh([00000006/84h/1h/0h])';
const _originlessWallet = 'legacy-wallet-without-origin';
const _contradictoryWallet = 'wpkh([00000004/84h/1h/0h])';

// Not in `wallet_metadatas`: the partition cannot classify it, so a dependent
// freeze is preserved and a dependent session is treated as admitted.
const _absentWallet = 'wpkh([0000000f/84h/0h/0h])';

const _swapColumns =
    'id,type,direction,status,is_testnet,key_index,creation_time,'
    'completion_time,receive_wallet_id,send_wallet_id,invoice,payment_address,'
    'payment_amount,receive_address,receive_txid,send_txid,preimage,'
    'refund_address,refund_txid,boltz_fees,lockup_fees,claim_fees,refund_fees,'
    'server_network_fees,was_direct_payment,recovered';

const _ownerSwapColumns =
    'id,type,direction,status,network,key_index,creation_time,'
    'completion_time,receive_wallet_id,send_wallet_id,invoice,payment_address,'
    'payment_amount,receive_address,receive_txid,send_txid,preimage,'
    'refund_address,refund_txid,boltz_fees,lockup_fees,claim_fees,refund_fees,'
    'server_network_fees,was_direct_payment,recovered,pending_lockup_tx,'
    'pending_lockup_txid,provider';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'one prepare imports only admitted mixed wallets and preserves the source',
    () async {
      final directory = await Directory.systemTemp.createTemp('mixed-cutover-');
      addTearDown(() async {
        await LifecycleAdmission.retryQuarantined();
        await directory.delete(recursive: true);
      });
      final secure = FakeSecureStoragePlatform().install();
      final source = File('${directory.path}/legacy.sqlite');
      await _seedMixedRoot(source, environment: 'mainnet');
      final sourceBefore = await _sourceSnapshot(source);

      final secrets = Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => directory.path,
      );
      final labelsKeys = secrets.databaseKeys(module: 'labels');
      final electrumKeys = secrets.databaseKeys(module: 'electrum');
      final preferencesKeys = secrets.databaseKeys(module: 'preferences');
      final signersKeys = secrets.databaseKeys(module: 'signers');
      for (final keys in [
        labelsKeys,
        electrumKeys,
        preferencesKeys,
        signersKeys,
      ]) {
        expect(await keys.getOrCreate(name: 'main'), isA<Ok>());
      }
      final secureBefore = Map<String, String>.of(secure.entries);

      final coordination = Directory('${directory.path}/coordination');
      final labelsFile = File('${directory.path}/labels.sqlite');
      final electrumFile = File('${directory.path}/electrum.sqlite');
      final preferencesFile = File('${directory.path}/preferences.sqlite');
      final signersFile = File('${directory.path}/signers.sqlite');
      final swapsFile = File('${directory.path}/swaps.sqlite');
      final payjoinFile = File('${directory.path}/payjoin.sqlite');
      final secretsFile = File('${directory.path}/secrets.sqlite');
      final cutover = _cutover(
        directory: coordination,
        source: source,
        participants: [
          signersWalletMetadataImport(file: signersFile, keys: signersKeys),
          PreferencesImport(
            file: preferencesFile,
            defaultRecoverBullServerUrl: recoverBullDefaultServerUrl,
            testingKeys: preferencesKeys,
          ),
          createElectrumImportForTesting(
            file: electrumFile,
            keys: electrumKeys,
          ),
          BoltzCutover(
            file: swapsFile,
            standalone: File('${directory.path}/boltz_swaps.sqlite'),
            executor: _nativeOpener(swapsFile),
          ).participant,
          PayjoinCutover(
            file: payjoinFile,
            standalone: File('${directory.path}/payjoin_standalone.sqlite'),
            executor: _nativeOpener(payjoinFile),
          ).participant,
          // Committed before labels so the checkpoint case below also proves a
          // retry never re-imports an already completed inventory.
          SecretsImport(file: secretsFile),
          createLabelsImportForTesting(file: labelsFile, keys: labelsKeys),
        ],
        destinationFamilies: [
          labelsFile,
          electrumFile,
          preferencesFile,
          signersFile,
          swapsFile,
          payjoinFile,
          secretsFile,
        ],
      );

      final prepared = await cutover.prepare();
      expect(prepared, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
      final runtime =
          (prepared as Ok<RuntimeAdmission, LegacyImportFailure>).value;
      try {
        _expectSecureEntries(
          secureBefore,
          secure.entries,
          allowedAdditions: const {'com.bullbitcoin.secrets/dek/secrets/main'},
        );
        expect(await _sourceSnapshot(source), sourceBefore);
        await _expectLegacyMarker(
          coordination,
          admitted: const [
            'electrum',
            'labels',
            'payjoin',
            'preferences',
            'secrets',
            'signers',
            'swaps',
          ],
        );

        await _expectPublicInventory(runtime, secretsFile);

        final labels = await _openEncrypted(runtime, labelsKeys, labelsFile);
        final electrum = await _openEncrypted(
          runtime,
          electrumKeys,
          electrumFile,
        );
        final preferences = await _openEncrypted(
          runtime,
          preferencesKeys,
          preferencesFile,
        );
        final signers = await _openEncrypted(runtime, signersKeys, signersFile);
        final swaps = await _openNative(runtime, swapsFile, schemaVersion: 1);
        final payjoin = await _openNative(
          runtime,
          payjoinFile,
          schemaVersion: 3,
        );

        await _expectMixedDestinations(
          labels: labels,
          electrum: electrum,
          preferences: preferences,
          signers: signers,
          swaps: swaps,
          payjoin: payjoin,
        );
        await _expectSourceRetained(source, abandoned: false);
      } finally {
        await runtime.close();
      }
    },
  );

  test(
    'a testnet and quarantine-only root keeps legacy access and no wallet',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'mixed-cutover-limited-',
      );
      addTearDown(() async {
        await LifecycleAdmission.retryQuarantined();
        await directory.delete(recursive: true);
      });
      final secure = FakeSecureStoragePlatform().install();
      final source = File('${directory.path}/legacy.sqlite');
      await _seedQuarantineOnlyRoot(source);
      final sourceBefore = await _sourceSnapshot(source);

      final pin = '12345678';
      final deadline = DateTime.now().add(const Duration(minutes: 5));
      final deadlineEpoch = deadline.millisecondsSinceEpoch;
      final keychain = LegacyAccessKeychainFixture();
      expect(await keychain.writePin(pin), isA<Ok>());
      expect(await keychain.writeFailedAttempts('2'), isA<Ok>());
      expect(await keychain.writeLockedUntil('$deadlineEpoch'), isA<Ok>());

      final secrets = Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => directory.path,
      );
      final preferencesKeys = secrets.databaseKeys(module: 'preferences');
      final secureBefore = Map<String, String>.of(secure.entries);
      final secretsFile = File('${directory.path}/secrets.sqlite');
      final preferencesFile = File('${directory.path}/preferences.sqlite');
      final coordination = Directory('${directory.path}/coordination');
      final cutover = _cutover(
        directory: coordination,
        source: source,
        participants: [
          PreferencesImport(
            file: preferencesFile,
            defaultRecoverBullServerUrl: recoverBullDefaultServerUrl,
            testingKeys: preferencesKeys,
          ),
          SecretsImport(file: secretsFile),
        ],
        destinationFamilies: [secretsFile, preferencesFile],
      );

      final prepared = await cutover.prepare();
      expect(prepared, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
      final runtime =
          (prepared as Ok<RuntimeAdmission, LegacyImportFailure>).value;
      try {
        _expectSecureEntries(
          secureBefore,
          secure.entries,
          allowedAdditions: const {
            'com.bullbitcoin.secrets/dek/preferences/main',
            'com.bullbitcoin.secrets/dek/secrets/main',
          },
        );
        expect(await _sourceSnapshot(source), sourceBefore);
        await _expectLegacyMarker(
          coordination,
          admitted: const ['preferences', 'secrets'],
        );

        final preferences = await _openEncrypted(
          runtime,
          preferencesKeys,
          preferencesFile,
        );
        expect(
          await _rows(
            preferences,
            'SELECT environment FROM settings ORDER BY id',
          ),
          [
            {'environment': 'testnet'},
          ],
        );

        final opened = await SecretsInventory.open(
          authority: SessionAuthority(),
          file: secretsFile,
          admission: runtime,
        );
        expect(opened, isA<Ok<SecretsInventory, DatabaseOpenFailure>>());
        final inventory =
            (opened as Ok<SecretsInventory, DatabaseOpenFailure>).value;
        try {
          expect(
            (await inventory.isProtected()).fold((value) => value, (_) => null),
            isTrue,
          );
          final status = await inventory.accessStatus();
          expect(status.fold((value) => value.failedAttempts, (_) => -1), 2);
          expect(
            status.fold(
              (value) => value.lockedUntil?.millisecondsSinceEpoch,
              (_) => null,
            ),
            deadlineEpoch,
          );
          expect(await inventory.listWallets(), isA<Err>());
          expect(
            (await inventory.unlock('${pin}0'))
                .fold((attempt) => attempt.accepted, (_) => true),
            isFalse,
          );
          expect(
            (await inventory.unlock(pin))
                .fold((attempt) => attempt.accepted, (_) => false),
            isTrue,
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
        expect(
          (await keychain.readPin()).fold(
            (value) => value == pin,
            (_) => false,
          ),
          isTrue,
        );
        expect(
          (await keychain.readFailedAttempts()).fold(
            (value) => value == '2',
            (_) => false,
          ),
          isTrue,
        );
        expect(
          (await keychain.readLockedUntil()).fold(
            (value) => value == '$deadlineEpoch',
            (_) => false,
          ),
          isTrue,
        );
      } finally {
        await runtime.close();
      }
    },
  );

  test(
    'a label checkpoint failure after earlier owners retries to the same rows',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'mixed-cutover-retry-',
      );
      addTearDown(() async {
        await LifecycleAdmission.retryQuarantined();
        await directory.delete(recursive: true);
      });
      final secure = FakeSecureStoragePlatform().install();
      final source = File('${directory.path}/legacy.sqlite');
      await _seedMixedRoot(source, environment: 'mainnet');
      final sourceBefore = await _sourceSnapshot(source);

      final secrets = Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => directory.path,
      );
      final labelsKeys = secrets.databaseKeys(module: 'labels');
      final electrumKeys = secrets.databaseKeys(module: 'electrum');
      final preferencesKeys = secrets.databaseKeys(module: 'preferences');
      final signersKeys = secrets.databaseKeys(module: 'signers');
      for (final keys in [
        labelsKeys,
        electrumKeys,
        preferencesKeys,
        signersKeys,
      ]) {
        expect(await keys.getOrCreate(name: 'main'), isA<Ok>());
      }
      final secureBefore = Map<String, String>.of(secure.entries);

      var failLabels = true;
      final completed = <String>[];
      final coordination = Directory('${directory.path}/coordination');
      final labelsFile = File('${directory.path}/labels.sqlite');
      final electrumFile = File('${directory.path}/electrum.sqlite');
      final preferencesFile = File('${directory.path}/preferences.sqlite');
      final signersFile = File('${directory.path}/signers.sqlite');
      final swapsFile = File('${directory.path}/swaps.sqlite');
      final payjoinFile = File('${directory.path}/payjoin.sqlite');
      final secretsFile = File('${directory.path}/secrets.sqlite');
      final cutover = _cutover(
        directory: coordination,
        source: source,
        steps: completed,
        participants: [
          signersWalletMetadataImport(file: signersFile, keys: signersKeys),
          PreferencesImport(
            file: preferencesFile,
            defaultRecoverBullServerUrl: recoverBullDefaultServerUrl,
            testingKeys: preferencesKeys,
          ),
          createElectrumImportForTesting(
            file: electrumFile,
            keys: electrumKeys,
          ),
          BoltzCutover(
            file: swapsFile,
            standalone: File('${directory.path}/boltz_swaps.sqlite'),
            executor: _nativeOpener(swapsFile),
          ).participant,
          PayjoinCutover(
            file: payjoinFile,
            standalone: File('${directory.path}/payjoin_standalone.sqlite'),
            executor: _nativeOpener(payjoinFile),
          ).participant,
          SecretsImport(file: secretsFile),
          createLabelsImportForTesting(
            file: labelsFile,
            keys: labelsKeys,
            checkpoint: (step) async {
              if (failLabels && step == 'import-rows') {
                failLabels = false;
                throw const FileSystemException(
                  'injected owner checkpoint failure',
                );
              }
            },
          ),
        ],
        destinationFamilies: [
          labelsFile,
          electrumFile,
          preferencesFile,
          signersFile,
          swapsFile,
          payjoinFile,
          secretsFile,
        ],
      );

      final first = await cutover.prepare();
      expect(first, isA<Err<RuntimeAdmission, LegacyImportFailure>>());
      expect(
        (first as Err<RuntimeAdmission, LegacyImportFailure>).failure,
        isA<LegacyImportUnavailable>(),
      );
      expect(completed.where((step) => step.startsWith('owner-')).toList(), [
        'owner-signers',
        'owner-preferences',
        'owner-electrum',
        'owner-swaps',
        'owner-payjoin',
        'owner-secrets',
      ]);
      await _expectLegacyMarker(
        coordination,
        admitted: const [
          'electrum',
          'payjoin',
          'preferences',
          'secrets',
          'signers',
          'swaps',
        ],
      );

      final second = await cutover.prepare();
      expect(second, isA<Ok<RuntimeAdmission, LegacyImportFailure>>());
      final runtime =
          (second as Ok<RuntimeAdmission, LegacyImportFailure>).value;
      try {
        expect(completed.where((step) => step.startsWith('owner-')).toList(), [
          'owner-signers',
          'owner-preferences',
          'owner-electrum',
          'owner-swaps',
          'owner-payjoin',
          'owner-secrets',
          'owner-labels',
        ]);
        _expectSecureEntries(
          secureBefore,
          secure.entries,
          allowedAdditions: const {'com.bullbitcoin.secrets/dek/secrets/main'},
        );
        expect(await _sourceSnapshot(source), sourceBefore);
        await _expectLegacyMarker(
          coordination,
          admitted: const [
            'electrum',
            'labels',
            'payjoin',
            'preferences',
            'secrets',
            'signers',
            'swaps',
          ],
        );

        // A retry after an owner checkpoint failure must leave each completed
        // owner exactly once, including the inventory, the derivations and the
        // receipts asserted here.
        await _expectPublicInventory(runtime, secretsFile);

        final labels = await _openEncrypted(runtime, labelsKeys, labelsFile);
        final electrum = await _openEncrypted(
          runtime,
          electrumKeys,
          electrumFile,
        );
        final preferences = await _openEncrypted(
          runtime,
          preferencesKeys,
          preferencesFile,
        );
        final signers = await _openEncrypted(runtime, signersKeys, signersFile);
        final swaps = await _openNative(runtime, swapsFile, schemaVersion: 1);
        final payjoin = await _openNative(
          runtime,
          payjoinFile,
          schemaVersion: 3,
        );

        await _expectMixedDestinations(
          labels: labels,
          electrum: electrum,
          preferences: preferences,
          signers: signers,
          swaps: swaps,
          payjoin: payjoin,
        );
        expect(
          (await labels
                  .customSelect(
                    "SELECT seq FROM sqlite_sequence WHERE name='labels'",
                  )
                  .getSingle())
              .read<int>('seq'),
          99,
        );
        await _expectSourceRetained(source, abandoned: false);
      } finally {
        await runtime.close();
      }
    },
  );
}

StorageCutover _cutover({
  required Directory directory,
  required File source,
  required List<LegacyImportParticipant> participants,
  required List<File> destinationFamilies,
  List<String>? steps,
}) => StorageCutover(
  directory: directory,
  legacy: LegacySourceStore(
    source: LegacySource(source, 16),
    create: SqliteDatabase.new,
  ),
  expectedOwners: splitV1Owners,
  participants: participants,
  destinationFamilies: destinationFamilies,
  durableStep: steps == null ? null : (step) async => steps.add(step),
);

Future<Result<QueryExecutor, LegacyImportFailure>> Function() Function(bool)
_nativeOpener(File file) =>
    (_) =>
        () async =>
            Ok<QueryExecutor, LegacyImportFailure>(NativeDatabase(file));

Future<_Probe> _openEncrypted(
  RuntimeAdmission runtime,
  DatabaseKeys keys,
  File file,
) async {
  final opened = await keys.open(
    name: 'main',
    file: file,
    existingSchemaVersion: 1,
  );
  expect(opened, isA<Ok<QueryExecutor, DatabaseOpenFailure>>());
  final probe = _Probe(
    (opened as Ok<QueryExecutor, DatabaseOpenFailure>).value,
  );
  runtime.track(probe.close);
  return probe;
}

Future<_Probe> _openNative(
  RuntimeAdmission runtime,
  File file, {
  required int schemaVersion,
}) async {
  final probe = _Probe(NativeDatabase(file), schemaVersion);
  await probe.customSelect('SELECT 1').get();
  runtime.track(probe.close);
  return probe;
}

final class _Probe extends GeneratedDatabase {
  _Probe(super.executor, [this._schemaVersion = 1]);

  final int _schemaVersion;

  @override
  int get schemaVersion => _schemaVersion;

  @override
  Iterable<TableInfo> get allTables => const [];
}

Future<List<Map<String, Object?>>> _rows(
  GeneratedDatabase database,
  String sql,
) async => [for (final row in await database.customSelect(sql).get()) row.data];

Future<void> _expectMixedDestinations({
  required GeneratedDatabase labels,
  required GeneratedDatabase electrum,
  required GeneratedDatabase preferences,
  required GeneratedDatabase signers,
  required GeneratedDatabase swaps,
  required GeneratedDatabase payjoin,
}) async {
  expect(
    await _rows(
      labels,
      'SELECT id,label,reference,type,origin FROM labels ORDER BY id',
    ),
    [
      {
        'id': 1,
        'label': 'global',
        'reference': 'global-reference',
        'type': 'tx',
        'origin': null,
      },
      {
        'id': 2,
        'label': 'admitted-bitcoin',
        'reference': 'bitcoin-reference',
        'type': 'tx',
        'origin': _bitcoinWallet,
      },
      {
        'id': 3,
        'label': 'admitted-liquid',
        'reference': 'liquid-reference',
        'type': 'tx',
        'origin': _liquidWallet,
      },
    ],
  );
  expect(
    await _rows(
      labels,
      'SELECT wallet_id,tx_id,vout FROM frozen_utxos '
      'ORDER BY wallet_id,tx_id,vout',
    ),
    [
      {'wallet_id': _liquidWallet, 'tx_id': 'tx-liquid', 'vout': 1},
      {'wallet_id': _originlessWallet, 'tx_id': 'tx-unknown', 'vout': 2},
      {
        'wallet_id': _contradictoryWallet,
        'tx_id': 'tx-contradiction',
        'vout': 3,
      },
      {'wallet_id': _absentWallet, 'tx_id': 'tx-absent', 'vout': 4},
      {'wallet_id': _bitcoinWallet, 'tx_id': 'tx-btc', 'vout': 0},
    ],
  );
  expect(
    await _rows(labels, 'SELECT id FROM legacy_import_receipts ORDER BY id'),
    [
      {'id': 'split-v1/labels'},
    ],
  );

  expect(
    await _rows(
      signers,
      'SELECT wallet_id,signer_device FROM wallet_signer_devices '
      'ORDER BY wallet_id',
    ),
    [
      {'wallet_id': _liquidWallet, 'signer_device': null},
      {'wallet_id': _bitcoinWallet, 'signer_device': 'bitbox02'},
    ],
  );
  expect(
    await _rows(signers, 'SELECT id FROM legacy_import_receipts ORDER BY id'),
    [
      {'id': 'split-v1/signers'},
    ],
  );

  expect(
    await _rows(
      preferences,
      'SELECT id,environment,bitcoin_unit,start_amounts_in_fiat,language,'
      'currency,hide_amounts,is_superuser,is_dev_mode_enabled,use_tor_proxy,'
      'tor_proxy_port,tor_transport_mode,last_successful_tor_transport,'
      'theme_mode,is_error_reporting_enabled,'
      'screen_capture_protection_enabled FROM settings ORDER BY id',
    ),
    [
      {
        'id': 1,
        'environment': 'mainnet',
        'bitcoin_unit': 'sats',
        'start_amounts_in_fiat': 1,
        'language': 'english',
        'currency': 'CAD',
        'hide_amounts': 0,
        'is_superuser': 1,
        'is_dev_mode_enabled': 1,
        'use_tor_proxy': 1,
        'tor_proxy_port': 9050,
        'tor_transport_mode': 'automatic',
        'last_successful_tor_transport': null,
        'theme_mode': 'system',
        'is_error_reporting_enabled': 1,
        'screen_capture_protection_enabled': 0,
      },
    ],
  );
  expect(
    await _rows(
      preferences,
      'SELECT id,is_permission_granted FROM recoverbull ORDER BY id',
    ),
    [
      {'id': 1, 'is_permission_granted': 1},
    ],
  );
  expect(
    await _rows(
      preferences,
      'SELECT id FROM legacy_import_receipts ORDER BY id',
    ),
    [
      {'id': 'split-v1/preferences'},
    ],
  );

  expect(
    await _rows(
      electrum,
      'SELECT url,network,priority,is_custom FROM electrum_servers ORDER BY url',
    ),
    [
      {
        'url': 'electrum.example',
        'network': 'bitcoinMainnet',
        'priority': 10,
        'is_custom': 1,
      },
    ],
  );
  expect(
    await _rows(
      electrum,
      'SELECT network,validate_domain,stop_gap,timeout,retry,socks5 '
      'FROM electrum_settings ORDER BY network',
    ),
    [
      {
        'network': 'bitcoinMainnet',
        'validate_domain': 1,
        'stop_gap': 20,
        'timeout': 5,
        'retry': 2,
        'socks5': null,
      },
    ],
  );
  // A legacy transaction cache has no network or wallet identity: it stays in
  // the retained source instead of being guessed into the owner.
  expect(
    await _rows(electrum, 'SELECT * FROM transactions ORDER BY txid'),
    isEmpty,
  );
  expect(
    await _rows(electrum, 'SELECT id FROM legacy_import_receipts ORDER BY id'),
    [
      {'id': 'split-v1/electrum'},
    ],
  );

  expect(
    await _rows(
      swaps,
      'SELECT $_ownerSwapColumns FROM swaps ORDER BY network,id',
    ),
    [
      _ownerSwap(
        id: 'swapabs00003',
        type: 'bitcoinToLightning',
        direction: 'send',
        status: 'pending',
        network: 'bitcoinMainnet',
        keyIndex: 9,
        creationTime: 1700000003,
        receiveWalletId: _absentWallet,
        invoice: 'lnbc-absent',
        paymentAddress: 'addr-absent',
        paymentAmount: 3000,
      ),
      _ownerSwap(
        id: 'swapbtc00001',
        type: 'bitcoinToLiquid',
        direction: 'send',
        status: 'pending',
        network: 'bitcoinMainnet',
        keyIndex: 7,
        creationTime: 1700000000,
        receiveWalletId: _bitcoinWallet,
        sendWalletId: _bitcoinWallet,
        invoice: 'lnbc-btc',
        paymentAddress: 'addr-btc',
        paymentAmount: 1000,
        receiveAddress: 'recv-btc',
        receiveTxid: 'rtx-btc',
        sendTxid: 'stx-btc',
        preimage: 'pre-btc',
        refundAddress: 'ref-btc',
        refundTxid: 'rftx-btc',
        boltzFees: 10,
        lockupFees: 11,
        claimFees: 12,
        refundFees: 13,
        serverNetworkFees: 14,
        wasDirectPayment: 1,
      ),
      _ownerSwap(
        id: 'swaplqd00002',
        type: 'lightningToLiquid',
        direction: 'receive',
        status: 'claimable',
        network: 'liquidMainnet',
        keyIndex: 8,
        creationTime: 1700000001,
        completionTime: 1700000002,
        receiveWalletId: _liquidWallet,
        sendWalletId: _liquidWallet,
        invoice: 'lnbc-liquid',
        paymentAddress: 'addr-liquid',
        paymentAmount: 2000,
        receiveAddress: 'recv-liquid',
        receiveTxid: 'rtx-liquid',
        sendTxid: 'stx-liquid',
        preimage: 'pre-liquid',
        refundAddress: 'ref-liquid',
        refundTxid: 'rftx-liquid',
        boltzFees: 20,
        lockupFees: 21,
        claimFees: 22,
        refundFees: 23,
        serverNetworkFees: 24,
        recovered: 1,
      ),
    ],
  );
  expect(
    await _rows(
      swaps,
      'SELECT id,network,enabled,balance_threshold_sats,'
      'trigger_balance_sats,fee_threshold_percent,block_till_next_execution,'
      'always_block,recipient_wallet_id,show_warning FROM auto_swap ORDER BY id',
    ),
    [
      {
        'id': 1,
        'network': 'liquidMainnet',
        'enabled': 1,
        'balance_threshold_sats': 250000,
        'trigger_balance_sats': 500000,
        'fee_threshold_percent': 1.0,
        'block_till_next_execution': 0,
        'always_block': 0,
        'recipient_wallet_id': _liquidWallet,
        'show_warning': 1,
      },
      {
        'id': 2,
        'network': 'liquidTestnet',
        'enabled': 0,
        'balance_threshold_sats': 300000,
        'trigger_balance_sats': 600000,
        'fee_threshold_percent': 2.0,
        'block_till_next_execution': 1,
        'always_block': 1,
        'recipient_wallet_id': null,
        'show_warning': 0,
      },
    ],
  );
  expect(await _rows(swaps, 'SELECT * FROM swap_data_migrations'), isEmpty);
  expect(
    await _rows(swaps, 'SELECT id FROM legacy_import_receipts ORDER BY id'),
    [
      {'id': 'split-v1/swaps'},
      {'id': 'standalone-v1/swaps/absent'},
    ],
  );

  expect(
    await _rows(
      payjoin,
      'SELECT network,uri,sender,wallet_id,original_psbt,original_tx_id,'
      'amount_sat,created_at,expire_after_sec,proposal_psbt,tx_id,is_expired,'
      'is_completed,is_aborted,has_network_evidence FROM payjoin_senders '
      'ORDER BY network,uri',
    ),
    [
      {
        'network': 'bitcoinMainnet',
        'uri': 'pj-btc',
        'sender': '[]',
        'wallet_id': _bitcoinWallet,
        'original_psbt': 'psbt-btc',
        'original_tx_id': 'otx-btc',
        'amount_sat': 1000,
        'created_at': 1700000100,
        'expire_after_sec': 3600,
        'proposal_psbt': null,
        'tx_id': null,
        'is_expired': 0,
        'is_completed': 0,
        'is_aborted': 0,
        'has_network_evidence': 1,
      },
      {
        'network': 'bitcoinMainnet',
        'uri': 'pj-liquid',
        'sender': '[]',
        'wallet_id': _liquidWallet,
        'original_psbt': 'psbt-liquid',
        'original_tx_id': 'otx-liquid',
        'amount_sat': 2000,
        'created_at': 1700000101,
        'expire_after_sec': 3600,
        'proposal_psbt': null,
        'tx_id': null,
        'is_expired': 0,
        'is_completed': 0,
        'is_aborted': 0,
        'has_network_evidence': 1,
      },
    ],
  );
  expect(
    await _rows(
      payjoin,
      'SELECT network,id,address,receiver,wallet_id,pj_uri,'
      'max_fee_rate_sat_per_vb,created_at,expire_after_sec,original_tx_bytes,'
      'original_tx_id,amount_sat,proposal_psbt,tx_id,is_expired,is_completed,'
      'is_aborted,is_trade FROM payjoin_receivers ORDER BY network,id',
    ),
    [
      {
        'network': 'bitcoinMainnet',
        'id': 'pjr-btc',
        'address': 'addr-r-btc',
        'receiver': '[]',
        'wallet_id': _bitcoinWallet,
        'pj_uri': 'pjuri-btc',
        'max_fee_rate_sat_per_vb': 1,
        'created_at': 1700000200,
        'expire_after_sec': 3600,
        'original_tx_bytes': null,
        'original_tx_id': 'rotx-btc',
        'amount_sat': 2000,
        'proposal_psbt': null,
        'tx_id': null,
        'is_expired': 0,
        'is_completed': 0,
        'is_aborted': 0,
        'is_trade': 0,
      },
      {
        'network': 'bitcoinMainnet',
        'id': 'pjr-liquid',
        'address': 'addr-r-liquid',
        'receiver': '[]',
        'wallet_id': _liquidWallet,
        'pj_uri': 'pjuri-liquid',
        'max_fee_rate_sat_per_vb': 2,
        'created_at': 1700000201,
        'expire_after_sec': 3600,
        'original_tx_bytes': null,
        'original_tx_id': 'rotx-liquid',
        'amount_sat': 3000,
        'proposal_psbt': null,
        'tx_id': null,
        'is_expired': 0,
        'is_completed': 0,
        'is_aborted': 0,
        'is_trade': 0,
      },
    ],
  );
  // No root policy exists at schema 16; the unified store starts from the
  // published defaults rather than inventing a historical preference.
  expect(
    await _rows(
      payjoin,
      'SELECT id,enabled,send_enabled,buy_enabled,sell_enabled,'
      'minimum_amount_sat,session_lifetime_seconds FROM payjoin_policies '
      'ORDER BY id',
    ),
    [
      {
        'id': 1,
        'enabled': 0,
        'send_enabled': 1,
        'buy_enabled': 1,
        'sell_enabled': 1,
        'minimum_amount_sat': 10000,
        'session_lifetime_seconds': 86400,
      },
    ],
  );
  expect(await _rows(payjoin, 'SELECT * FROM payjoin_migrations'), isEmpty);
  expect(
    await _rows(payjoin, 'SELECT id FROM legacy_import_receipts ORDER BY id'),
    [
      {'id': 'root-payjoin-quarantine/2s/2r'},
      {'id': 'split-v1/payjoin'},
      {'id': 'standalone-v1/payjoin/absent'},
    ],
  );
}

Map<String, Object?> _ownerSwap({
  required String id,
  required String type,
  required String direction,
  required String status,
  required String network,
  required int keyIndex,
  required int creationTime,
  int? completionTime,
  String? receiveWalletId,
  String? sendWalletId,
  String? invoice,
  String? paymentAddress,
  int? paymentAmount,
  String? receiveAddress,
  String? receiveTxid,
  String? sendTxid,
  String? preimage,
  String? refundAddress,
  String? refundTxid,
  int? boltzFees,
  int? lockupFees,
  int? claimFees,
  int? refundFees,
  int? serverNetworkFees,
  int wasDirectPayment = 0,
  int recovered = 0,
}) => {
  'id': id,
  'type': type,
  'direction': direction,
  'status': status,
  'network': network,
  'key_index': keyIndex,
  'creation_time': creationTime,
  'completion_time': completionTime,
  'receive_wallet_id': receiveWalletId,
  'send_wallet_id': sendWalletId,
  'invoice': invoice,
  'payment_address': paymentAddress,
  'payment_amount': paymentAmount,
  'receive_address': receiveAddress,
  'receive_txid': receiveTxid,
  'send_txid': sendTxid,
  'preimage': preimage,
  'refund_address': refundAddress,
  'refund_txid': refundTxid,
  'boltz_fees': boltzFees,
  'lockup_fees': lockupFees,
  'claim_fees': claimFees,
  'refund_fees': refundFees,
  'server_network_fees': serverNetworkFees,
  'was_direct_payment': wasDirectPayment,
  'recovered': recovered,
  'pending_lockup_tx': null,
  'pending_lockup_txid': null,
  'provider': 'boltz',
};

Future<void> _expectLegacyMarker(
  Directory coordination, {
  required List<String> admitted,
}) async {
  final marker = jsonDecode(
    await File('${coordination.path}/split-v1.json').readAsString(),
  ) as Map<String, dynamic>;
  expect(marker['version'], 2);
  expect(marker['protocol'], 'split-v1');
  expect(marker['sourceSchemaVersion'], 16);
  expect(marker['state'], 'importing');
  expect(marker['initialFresh'], isFalse);
  expect(marker['sourceEstablished'], isTrue);
  final origins = marker['origins'] as Map<String, dynamic>;
  expect(origins.keys.toSet(), splitV1Owners);
  expect(origins.values.toSet(), {'legacy'});
  expect(marker['admittedOwners'], admitted);
}

Future<void> _seedMixedRoot(File source, {required String environment}) async {
  final database = v16.DatabaseAtV16(NativeDatabase(source));
  try {
    await _insertWallet(
      database,
      _bitcoinWallet,
      'bitcoinMainnet',
      _bitcoinXpub,
      'bitbox02',
      signer: 'none',
      masterFingerprint: _bitcoinFingerprint,
      externalDescriptor: _bitcoinExternal,
      internalDescriptor: _bitcoinInternal,
    );
    await _insertWallet(
      database,
      _liquidWallet,
      'liquidMainnet',
      _liquidXpub,
      null,
      signer: 'none',
      masterFingerprint: _liquidFingerprint,
      externalDescriptor: _liquidExternal,
      internalDescriptor: _liquidInternal,
    );
    await _insertWallet(
      database,
      _testnetWallet,
      'bitcoinTestnet',
      'tpub-testnet',
      'coldcardMk4',
    );
    await _insertWallet(
      database,
      _regtestWallet,
      'bitcoinRegtest',
      'tpub-regtest',
      'ledgerNanoX',
    );
    await _insertWallet(
      database,
      _liquidTestnetWallet,
      'liquidTestnet',
      'tpub-liquid-testnet',
      'bitbox02',
    );
    await _insertWallet(
      database,
      _originlessWallet,
      'bitcoinMainnet',
      'xpub-originless',
      'ledgerNanoX',
    );
    await _insertWallet(
      database,
      _contradictoryWallet,
      'bitcoinTestnet',
      'xpub-contradiction',
      'bitbox02',
    );

    await database.customStatement(
      '''
      INSERT INTO labels (id,label,reference,type,origin) VALUES
        (1,'global','global-reference','tx',NULL),
        (2,'admitted-bitcoin','bitcoin-reference','tx',?),
        (3,'admitted-liquid','liquid-reference','tx',?),
        (4,'excluded-testnet','testnet-reference','tx',?),
        (5,'excluded-regtest','regtest-reference','tx',?),
        (6,'quarantined-contradiction','contradiction-reference','tx',?),
        (7,'quarantined-originless','originless-reference','tx',?),
        (8,'quarantined-absent','absent-reference','tx',?)
    ''',
      [
        _bitcoinWallet,
        _liquidWallet,
        _testnetWallet,
        _regtestWallet,
        _contradictoryWallet,
        _originlessWallet,
        _absentWallet,
      ],
    );
    await database.customStatement(
      "DELETE FROM sqlite_sequence WHERE name='labels'",
    );
    await database.customStatement(
      "INSERT INTO sqlite_sequence (name,seq) VALUES ('labels',99)",
    );

    await database.customStatement(
      '''
      INSERT INTO frozen_utxos (wallet_id,tx_id,vout) VALUES
        (?, 'tx-btc', 0),
        (?, 'tx-liquid', 1),
        (?, 'tx-testnet', 0),
        (?, 'tx-regtest', 0),
        (?, 'tx-unknown', 2),
        (?, 'tx-contradiction', 3),
        (?, 'tx-absent', 4)
    ''',
      [
        _bitcoinWallet,
        _liquidWallet,
        _testnetWallet,
        _regtestWallet,
        _originlessWallet,
        _contradictoryWallet,
        _absentWallet,
      ],
    );

    await _insertSettings(database, environment);
    await database.customStatement(
      'INSERT INTO recoverbull (id,url,is_permission_granted) VALUES (1,?,1)',
      [recoverBullDefaultServerUrl],
    );

    await _insertSwap(database, 'swapbtc00001', [
      'swapbtc00001',
      'bitcoinToLiquid',
      'send',
      'pending',
      0,
      7,
      1700000000,
      null,
      _bitcoinWallet,
      _bitcoinWallet,
      'lnbc-btc',
      'addr-btc',
      1000,
      'recv-btc',
      'rtx-btc',
      'stx-btc',
      'pre-btc',
      'ref-btc',
      'rftx-btc',
      10,
      11,
      12,
      13,
      14,
      1,
      0,
    ]);
    await _insertSwap(database, 'swaplqd00002', [
      'swaplqd00002',
      'lightningToLiquid',
      'receive',
      'claimable',
      0,
      8,
      1700000001,
      1700000002,
      _liquidWallet,
      _liquidWallet,
      'lnbc-liquid',
      'addr-liquid',
      2000,
      'recv-liquid',
      'rtx-liquid',
      'stx-liquid',
      'pre-liquid',
      'ref-liquid',
      'rftx-liquid',
      20,
      21,
      22,
      23,
      24,
      0,
      1,
    ]);
    await _insertSwap(database, 'swapabs00003', [
      'swapabs00003',
      'bitcoinToLightning',
      'send',
      'pending',
      0,
      9,
      1700000003,
      null,
      _absentWallet,
      null,
      'lnbc-absent',
      'addr-absent',
      3000,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      0,
      0,
    ]);
    await _insertSwap(database, 'swaptst00004', [
      'swaptst00004',
      'bitcoinToLightning',
      'send',
      'pending',
      1,
      10,
      1700000004,
      null,
      _testnetWallet,
      null,
      'lnbc-test',
      'addr-test',
      4000,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      0,
      0,
    ]);
    await _insertSwap(database, 'swapqtn00005', [
      'swapqtn00005',
      'notARealSwapType',
      'send',
      'pending',
      0,
      11,
      1700000005,
      null,
      _bitcoinWallet,
      null,
      'lnbc-quarantine',
      'addr-quarantine',
      5000,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      0,
      0,
    ]);

    await database.customStatement(
      '''
      INSERT INTO auto_swap (id,enabled,balance_threshold_sats,
        trigger_balance_sats,fee_threshold_percent,block_till_next_execution,
        always_block,recipient_wallet_id,show_warning) VALUES
        (1,1,250000,500000,1.0,0,0,?,1),
        (2,1,300000,600000,2.0,1,1,?,0)
    ''',
      [_liquidWallet, _testnetWallet],
    );

    await database.customStatement(
      '''
      INSERT INTO payjoin_senders (uri,is_testnet,sender,wallet_id,
        original_psbt,original_tx_id,amount_sat,created_at,expire_after_sec,
        proposal_psbt,tx_id,is_expired,is_completed) VALUES
        (?,0,'[]',?,'psbt-btc','otx-btc',1000,1700000100,3600,NULL,NULL,0,0),
        (?,0,'[]',?,'psbt-liquid','otx-liquid',2000,1700000101,3600,
          NULL,NULL,0,0),
        (?,1,'[]',?,'psbt-testnet','otx-testnet',3000,1700000102,3600,
          NULL,NULL,0,0),
        (?,0,'[]',?,'psbt-quarantine','otx-quarantine',4000,1700000103,3600,
          NULL,NULL,0,0)
    ''',
      [
        'pj-btc',
        _bitcoinWallet,
        'pj-liquid',
        _liquidWallet,
        'pj-testnet',
        _testnetWallet,
        'pj-quarantine',
        _contradictoryWallet,
      ],
    );
    await database.customStatement(
      '''
      INSERT INTO payjoin_receivers (id,address,is_testnet,receiver,wallet_id,
        pj_uri,max_fee_rate_sat_per_vb,created_at,expire_after_sec,
        original_tx_bytes,original_tx_id,amount_sat,proposal_psbt,tx_id,
        is_expired,is_completed) VALUES
        ('pjr-btc','addr-r-btc',0,'[]',?,'pjuri-btc',1,1700000200,3600,
          NULL,'rotx-btc',2000,NULL,NULL,0,0),
        ('pjr-liquid','addr-r-liquid',0,'[]',?,'pjuri-liquid',2,1700000201,
          3600,NULL,'rotx-liquid',3000,NULL,NULL,0,0),
        ('pjr-testnet','addr-r-testnet',1,'[]',?,'pjuri-testnet',3,
          1700000202,3600,NULL,'rotx-testnet',4000,NULL,NULL,0,0),
        ('pjr-quarantine','addr-r-quarantine',0,'[]',?,'pjuri-quarantine',4,
          1700000203,3600,NULL,'rotx-quarantine',5000,NULL,NULL,0,0)
    ''',
      [_bitcoinWallet, _liquidWallet, _testnetWallet, _contradictoryWallet],
    );

    await database.customStatement('''
      INSERT INTO electrum_servers (url,network,priority,is_custom)
        VALUES ('electrum.example','bitcoinMainnet',10,1)
    ''');
    await database.customStatement('''
      INSERT INTO electrum_settings (network,validate_domain,stop_gap,timeout,
        retry,socks5) VALUES ('bitcoinMainnet',1,20,5,2,NULL)
    ''');
    await database.customStatement('''
      INSERT INTO transactions (txid,version,size,vsize,locktime,vin,vout,
        blockhash,height,confirmations,time,blocktime) VALUES
        ('electrum-cache',2,'00042','21',0,' [ ] ',' [] ',
          NULL,NULL,0,NULL,NULL)
    ''');
    await database.customStatement(
      'INSERT INTO bip85_derivations '
      '(path,xprv_fingerprint,application,status,alias) VALUES '
      '(?,?,?,?,?), (?,?,?,?,NULL)',
      [
        "m/83696968'/39'/0'/12'/0'",
        'aabbccdd',
        'whatsapp',
        'active',
        'work',
        "m/83696968'/39'/0'/12'/1'",
        'aabbccdd',
        'whatsapp',
        'retired',
      ],
    );
  } finally {
    await database.close();
  }
}

Future<void> _seedQuarantineOnlyRoot(File source) async {
  final database = v16.DatabaseAtV16(NativeDatabase(source));
  try {
    await _insertWallet(
      database,
      _testnetWallet,
      'bitcoinTestnet',
      'tpub-testnet',
      'coldcardMk4',
    );
    await _insertWallet(
      database,
      _regtestWallet,
      'bitcoinRegtest',
      'tpub-regtest',
      'bitbox02',
    );
    await _insertWallet(
      database,
      _liquidTestnetWallet,
      'liquidTestnet',
      'tpub-liquid-testnet',
      null,
    );
    await _insertWallet(
      database,
      _originlessWallet,
      'bitcoinMainnet',
      'xpub-originless',
      'ledgerNanoX',
    );
    await _insertWallet(
      database,
      _contradictoryWallet,
      'bitcoinTestnet',
      'xpub-contradiction',
      'bitbox02',
    );
    await _insertSettings(database, 'testnet');
  } finally {
    await database.close();
  }
}

Future<void> _insertWallet(
  v16.DatabaseAtV16 database,
  String id,
  String network,
  String xpub,
  String? signerDevice, {
  String signer = 'local',
  String? masterFingerprint,
  String? externalDescriptor,
  String? internalDescriptor,
}) => database.customStatement(
  'INSERT INTO wallet_metadatas (id,network,master_fingerprint,'
  'xpub_fingerprint,is_encrypted_vault_tested,is_physical_backup_tested,'
  'latest_encrypted_backup,latest_physical_backup,xpub,'
  'external_public_descriptor,internal_public_descriptor,signer,'
  'signer_device,is_default,label,synced_at,birthday) VALUES '
  '(?,?,?,?,0,0,NULL,NULL,?,?,?,?,?,0,NULL,NULL,NULL)',
  [
    id,
    network,
    masterFingerprint ?? 'master-$id',
    'xpub-fingerprint-$id',
    xpub,
    externalDescriptor ?? 'external-$id',
    internalDescriptor ?? 'internal-$id',
    signer,
    signerDevice,
  ],
);

Future<void> _insertSettings(v16.DatabaseAtV16 database, String environment) =>
    database.customStatement(
      'INSERT INTO settings (id,environment,bitcoin_unit,start_amounts_in_fiat,'
      'language,currency,hide_amounts,is_superuser,is_dev_mode_enabled,'
      'use_tor_proxy,tor_proxy_port,tor_transport_mode,'
      'last_successful_tor_transport,theme_mode,is_error_reporting_enabled,'
      'screen_capture_protection_enabled,exchange_testnet_basic_auth_username,'
      'exchange_testnet_basic_auth_password) VALUES '
      '(1,?,?,1,?,?,0,1,1,1,9050,?,NULL,?,1,0,?,?)',
      [
        environment,
        'sats',
        'english',
        'CAD',
        'automatic',
        'system',
        'exchange-user',
        'exchange-password',
      ],
    );

Future<void> _insertSwap(
  v16.DatabaseAtV16 database,
  String _,
  List<Object?> values,
) => database.customStatement(
  'INSERT INTO swaps ($_swapColumns) VALUES '
  '(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
  values,
);

Future<void> _expectSourceRetained(
  File source, {
  required bool abandoned,
}) async {
  final database = sqlite.sqlite3.open(
    source.path,
    mode: sqlite.OpenMode.readOnly,
  );
  try {
    int count(String table) =>
        database.select('SELECT COUNT(*) AS total FROM $table').single['total']
            as int;
    expect(count('wallet_metadatas'), 7);
    expect(count('labels'), 8);
    expect(count('frozen_utxos'), 7);
    expect(count('swaps'), 5);
    expect(count('auto_swap'), 2);
    expect(count('payjoin_senders'), 4);
    expect(count('payjoin_receivers'), 4);
    expect(count('electrum_servers'), 1);
    expect(count('electrum_settings'), 1);
    expect(count('bip85_derivations'), 2);
    expect(count('transactions'), 1);
    expect(count('settings'), 1);
    expect(count('recoverbull'), 1);
    expect(
      database.select("SELECT label FROM labels WHERE id = 4").single['label'],
      'excluded-testnet',
    );
    expect(
      database
          .select("SELECT type FROM swaps WHERE id = 'swaptst00004'")
          .single['type'],
      'bitcoinToLightning',
    );
    if (abandoned) {
      // The retained source is the same on a failed and a completed prepare.
      expect(database.userVersion, 16);
    }
  } finally {
    database.close();
  }
}

/// Public proof of the admitted inventory: exactly the two admitted mainnet
/// wallets and both BIP85 rows, each decoded through the public records, plus
/// the access state. Nothing excluded or quarantined appears in the view.
Future<void> _expectPublicInventory(RuntimeAdmission runtime, File file) async {
  final opened = await SecretsInventory.open(
    authority: SessionAuthority(),
    file: file,
    admission: runtime,
  );
  expect(opened, isA<Ok<SecretsInventory, DatabaseOpenFailure>>());
  final inventory = (opened as Ok<SecretsInventory, DatabaseOpenFailure>).value;
  try {
    // No source wallet carried a PIN, so the imported view needs no credential.
    expect(
      (await inventory.isProtected()).fold((value) => value, (_) => true),
      isFalse,
    );
    final status = await inventory.accessStatus();
    expect(status, isA<Ok<AccessAttempt, SecretFailure>>());
    final attempt = (status as Ok<AccessAttempt, SecretFailure>).value;
    expect(attempt.accepted, isFalse);
    expect(attempt.failedAttempts, 0);
    expect(attempt.lockedUntil, null);

    final bitcoin = await inventory.walletsForNetwork(BitcoinNetwork.mainnet);
    expect(bitcoin, isA<Ok<WalletSelection, SecretFailure>>());
    final bitcoinSelection =
        (bitcoin as Ok<WalletSelection, SecretFailure>).value;
    expect(bitcoinSelection.isComplete, isTrue);
    expect(bitcoinSelection.wallets, hasLength(1));
    final bitcoinWallet = bitcoinSelection.wallets.single;
    expect(bitcoinWallet.id, _bitcoinWallet);
    expect(bitcoinWallet.network, BitcoinNetwork.mainnet);
    expect(bitcoinWallet.scriptType, ScriptType.bip84);
    expect(bitcoinWallet.signer, WalletSigner.none);
    expect(bitcoinWallet.masterFingerprint?.hex, _bitcoinFingerprint);
    expect(bitcoinWallet.secretFingerprint, null);
    expect(bitcoinWallet.derivationPath, 'm/84h/0h/0h');
    expect(bitcoinWallet.label, null);
    expect(bitcoinWallet.isDefault, isFalse);

    for (final Network network in <Network>[
      BitcoinNetwork.testnet,
      BitcoinNetwork.regtest,
      LiquidNetwork.testnet,
      LiquidNetwork.regtest,
    ]) {
      final result = await inventory.walletsForNetwork(network);
      expect(result, isA<Ok<WalletSelection, SecretFailure>>());
      final selection = (result as Ok<WalletSelection, SecretFailure>).value;
      expect(selection.wallets, isEmpty, reason: '${network.env.name} wallets');
      expect(selection.isComplete, isTrue);
    }

    final liquid = await inventory.walletsForNetwork(LiquidNetwork.mainnet);
    expect(liquid, isA<Ok<WalletSelection, SecretFailure>>());
    final liquidSelection =
        (liquid as Ok<WalletSelection, SecretFailure>).value;
    expect(liquidSelection.isComplete, isTrue);
    expect(liquidSelection.wallets, hasLength(1));
    final liquidWallet = liquidSelection.wallets.single;
    expect(liquidWallet.id, _liquidWallet);
    expect(liquidWallet.network, LiquidNetwork.mainnet);
    expect(liquidWallet.scriptType, ScriptType.bip84);
    expect(liquidWallet.signer, WalletSigner.none);
    expect(liquidWallet.masterFingerprint?.hex, _liquidFingerprint);
    expect(liquidWallet.secretFingerprint, null);
    expect(liquidWallet.derivationPath, 'm/84h/1776h/0h');
    expect(liquidWallet.label, null);
    expect(liquidWallet.isDefault, isFalse);

    // The public list is the full raw projection and, because it is view
    // scoped, it also proves exactly which wallets the view admits.
    final wallets = await inventory.listWallets();
    expect(wallets, isA<Ok<List<RegisteredWallet>, SecretFailure>>());
    expect(
      (wallets as Ok<List<RegisteredWallet>, SecretFailure>).value.map(
        _walletFields,
      ),
      [
        {
          'id': _liquidWallet,
          'secret_fingerprint': null,
          'master_fingerprint': _liquidFingerprint,
          'signer': 'none',
          'network': 'liquidMainnet',
          'xpub': _liquidXpub,
          'external_descriptor': _liquidExternal,
          'internal_descriptor': _liquidInternal,
          'label': null,
          'birthday': null,
          'is_default': false,
        },
        {
          'id': _bitcoinWallet,
          'secret_fingerprint': null,
          'master_fingerprint': _bitcoinFingerprint,
          'signer': 'none',
          'network': 'bitcoinMainnet',
          'xpub': _bitcoinXpub,
          'external_descriptor': _bitcoinExternal,
          'internal_descriptor': _bitcoinInternal,
          'label': null,
          'birthday': null,
          'is_default': false,
        },
      ],
    );

    final derivations = await inventory.listDerivations();
    expect(derivations, isA<Ok<List<RecordedDerivation>, SecretFailure>>());
    expect(
      (derivations as Ok<List<RecordedDerivation>, SecretFailure>).value.map(
        _derivationFields,
      ),
      [
        {
          'parent_fingerprint': 'aabbccdd',
          'path': "m/83696968'/39'/0'/12'/0'",
          'application': 'whatsapp',
          'status': 'active',
          'alias': 'work',
        },
        {
          'parent_fingerprint': 'aabbccdd',
          'path': "m/83696968'/39'/0'/12'/1'",
          'application': 'whatsapp',
          'status': 'retired',
          'alias': null,
        },
      ],
    );
  } finally {
    await inventory.close();
  }
}

Map<String, Object?> _walletFields(RegisteredWallet wallet) => {
  'id': wallet.id,
  'secret_fingerprint': wallet.secretFingerprint,
  'master_fingerprint': wallet.masterFingerprint,
  'signer': wallet.signer,
  'network': wallet.network,
  'xpub': wallet.xpub,
  'external_descriptor': wallet.externalDescriptor,
  'internal_descriptor': wallet.internalDescriptor,
  'label': wallet.label,
  'birthday': wallet.birthday,
  'is_default': wallet.isDefault,
};

Map<String, Object?> _derivationFields(RecordedDerivation derivation) => {
  'parent_fingerprint': derivation.parentFingerprint,
  'path': derivation.path,
  'application': derivation.application,
  'status': derivation.status,
  'alias': derivation.alias,
};

/// Exact keystore comparison: no unlisted addition, removal or rewrite.
void _expectSecureEntries(
  Map<String, String> before,
  Map<String, String> after, {
  Set<String> allowedAdditions = const {},
}) {
  expect(after.keys.toSet().difference(before.keys.toSet()), allowedAdditions);
  expect(before.keys.toSet().difference(after.keys.toSet()), isEmpty);
  for (final entry in before.entries) {
    // Compare booleans so a failure names the key without printing its value.
    expect(
      after[entry.key] == entry.value,
      isTrue,
      reason: 'keystore entry ${entry.key} must keep its value',
    );
  }
}

/// Logical content of every source table. Raw file bytes are not stable
/// because SQLite rewrites its journal-mode header on open even when no row
/// changes, so the cutover's "source unchanged" promise is checked here.
Future<Map<String, Object?>> _sourceSnapshot(File source) async {
  final database = sqlite.sqlite3.open(
    source.path,
    mode: sqlite.OpenMode.readOnly,
  );
  try {
    final tables = database.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    return {
      'userVersion': database.userVersion,
      for (final table in tables)
        table['name'] as String: [
          for (final row in database.select(
            'SELECT * FROM "${table['name']}" ORDER BY rowid',
          ))
            row.values.toList(),
        ],
    };
  } finally {
    database.close();
  }
}
