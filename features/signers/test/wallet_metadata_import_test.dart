import 'dart:io';

import 'package:drift/drift.dart' show QueryExecutor;
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:signers/signers.dart';
import 'package:signers/src/data/signer_devices.dart'
    show SignerDevicesDatabase;
import 'package:signers/storage.dart';
import 'package:sqlite3/sqlite3.dart';

/// An admitted Bitcoin mainnet wallet with a stored device.
const _bitbox = 'wpkh([73c5da0a/84h/0h/0h])xpub6Mainnet/0/*';

/// A second admitted Bitcoin mainnet wallet whose device is null.
const _nullDevice = 'sh(wpkh([73c5da0a/49h/0h/0h]))ypub6Mainnet/0/*';

/// A coherent Bitcoin testnet wallet, excluded with its network.
const _testnet = 'wpkh([73c5da0a/84h/1h/0h])tpubTestnet/0/*';

/// A wallet whose id carries no origin: quarantined as unresolved.
const _unresolved = 'legacy-wallet-without-origin';

/// A test-network id carrying a mainnet key prefix: quarantined as
/// contradictory.
const _contradiction = 'wpkh([73c5da0a/84h/1h/0h])xpubContradiction/0/*';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'imports the historical nullable signer_device by exact wallet id',
    () async {
      final workspace = await _Workspace.create();
      addTearDown(workspace.dispose);
      final source = _source(workspace.directory, 'legacy.sqlite', '''
        INSERT INTO wallet_metadatas VALUES
          ('$_bitbox', 'bitcoinMainnet', 'xpub6Mainnet', 'bitbox02'),
          ('$_nullDevice', 'bitcoinMainnet', 'ypub6Mainnet', NULL);
      ''');

      final results = await workspace.import([source, source]);
      expect(results, everyElement(isA<Ok<void, LegacyImportFailure>>()));
      expect(await workspace.readiness(), OwnerReadiness.imported);
      // Both admitted rows are copied verbatim, including the raw null.
      expect(await workspace.associations(), {
        _bitbox: 'bitbox02',
        _nullDevice: null,
      });
      expect(await workspace.readable([_bitbox, _nullDevice]), {
        _bitbox: SignerDevice.bitbox02,
        _nullDevice: null,
      });
      expect(await source.exists(), isTrue);
    },
  );

  test(
    'imports only admitted mainnet associations from a mixed source',
    () async {
      final workspace = await _Workspace.create();
      addTearDown(workspace.dispose);
      final source = _source(workspace.directory, 'legacy.sqlite', '''
        INSERT INTO wallet_metadatas VALUES
          ('$_bitbox', 'bitcoinMainnet', 'xpub6Mainnet', 'bitbox02'),
          ('$_nullDevice', 'bitcoinMainnet', 'ypub6Mainnet', NULL),
          ('$_testnet', 'bitcoinTestnet', 'tpubTestnet', 'coldcardMk4'),
          ('$_unresolved', 'bitcoinMainnet', 'xpubUnresolved', 'ledgerNanoX'),
          ('$_contradiction', 'bitcoinTestnet', 'xpubContradiction',
            'bitbox02');
      ''');
      final bytes = await source.readAsBytes();

      final results = await workspace.import([source, source]);
      expect(results, everyElement(isA<Ok<void, LegacyImportFailure>>()));
      expect(await workspace.readiness(), OwnerReadiness.imported);
      // Excluded and quarantined wallets never reach the destination, so a
      // replay of the same source stays exactly the same two rows.
      expect(await workspace.associations(), {
        _bitbox: 'bitbox02',
        _nullDevice: null,
      });
      // Their stored associations are not readable either.
      expect(
        await workspace.readable([
          _bitbox,
          _nullDevice,
          _testnet,
          _unresolved,
          _contradiction,
        ]),
        {
          _bitbox: SignerDevice.bitbox02,
          _nullDevice: null,
          _testnet: null,
          _unresolved: null,
          _contradiction: null,
        },
      );
      // The source is read-only during the import.
      expect(await source.readAsBytes(), bytes);
      expect(await source.exists(), isTrue);
    },
  );

  test('a rejected source leaves no rows and no receipt', () async {
    final workspace = await _Workspace.create();
    addTearDown(workspace.dispose);
    // An id that is not text cannot be keyed, so the shared partition fails
    // closed instead of guessing a network.
    final rejected = _source(workspace.directory, 'rejected.sqlite', '''
      INSERT INTO wallet_metadatas VALUES
        ('$_bitbox', 'bitcoinMainnet', 'xpub6Mainnet', 'bitbox02'),
        (x'00', 'bitcoinMainnet', 'xpubUnreadable', 'coldcardMk4');
    ''');

    final first = await workspace.import([rejected]);
    expect(
      first.single,
      isA<Err<void, LegacyImportFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<LegacyImportVerificationFailed>(),
      ),
    );
    // The rejected copy and its claim are rolled back.
    expect(await workspace.readiness(), OwnerReadiness.pending);
    expect(await workspace.associations(), isEmpty);

    final accepted = _source(workspace.directory, 'accepted.sqlite', '''
      INSERT INTO wallet_metadatas VALUES
        ('$_bitbox', 'bitcoinMainnet', 'xpub6Mainnet', 'bitbox02');
    ''');
    expect(
      (await workspace.import([accepted])).single,
      isA<Ok<void, LegacyImportFailure>>(),
    );
    expect(await workspace.associations(), {_bitbox: 'bitbox02'});
    expect(await workspace.readiness(), OwnerReadiness.imported);
  });
}

/// A schema-16 historical source holding [rows] in `wallet_metadatas`.
File _source(Directory directory, String name, String rows) {
  final file = File('${directory.path}/$name');
  final database = sqlite3.open(file.path);
  try {
    database.execute('''
      CREATE TABLE wallet_metadatas (
        id TEXT PRIMARY KEY,
        network TEXT,
        xpub TEXT,
        signer_device TEXT
      );
      $rows
    ''');
    database.userVersion = 16;
  } finally {
    database.close();
  }
  return file;
}

/// The signers owner against a real encrypted destination and a real source.
final class _Workspace {
  final Directory directory;
  final File file;
  final DatabaseKeys keys;
  final LegacyImportParticipant participant;
  final NativeFileGate gate;

  const _Workspace._(
    this.directory,
    this.file,
    this.keys,
    this.participant,
    this.gate,
  );

  static Future<_Workspace> create() async {
    final directory = await Directory.systemTemp.createTemp(
      'signers-metadata-',
    );
    FakeSecureStoragePlatform().install();
    final file = File('${directory.path}/signers.sqlite');
    final keys = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => directory.path,
    ).databaseKeys(module: 'signers');
    return _Workspace._(
      directory,
      file,
      keys,
      signersWalletMetadataImport(file: file, keys: keys),
      NativeFileGate(File('${directory.path}/gate')),
    );
  }

  Future<void> dispose() => directory.delete(recursive: true);

  /// Prepares the import once and replays [sources] on the same owner.
  Future<List<Result<void, LegacyImportFailure>>> import(
    List<File> sources,
  ) async {
    final exclusive = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    final results = <Result<void, LegacyImportFailure>>[];
    try {
      final prepared = await participant.prepare(exclusive, OwnerOrigin.legacy);
      final owner = (prepared as Ok<PreparedOwner, LegacyImportFailure>).value;
      try {
        for (final source in sources) {
          results.add(await owner.importLegacy(LegacySource(source, 16)));
        }
      } finally {
        expect(await owner.close(), isA<Ok>());
      }
    } finally {
      await exclusive.close();
    }
    return results;
  }

  Future<OwnerReadiness> readiness() async {
    final admission = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    try {
      final inspected = await participant.inspect(admission);
      return (inspected as Ok<OwnerReadiness, LegacyImportFailure>).value;
    } finally {
      await admission.close();
    }
  }

  /// The exact destination rows, ordered by wallet id.
  Future<Map<String, String?>> associations() async {
    final opened = await keys.open(
      name: 'main',
      file: file,
      existingSchemaVersion: 1,
    );
    final database = SignerDevicesDatabase(
      (opened as Ok<QueryExecutor, DatabaseOpenFailure>).value,
    );
    try {
      final rows = await database
          .customSelect(
            'SELECT wallet_id, signer_device FROM wallet_signer_devices '
            'ORDER BY wallet_id',
          )
          .get();
      return {
        for (final row in rows)
          row.read<String>('wallet_id'): row.read<String?>('signer_device'),
      };
    } finally {
      await database.close();
    }
  }

  /// What the Signers feature can read for each wallet id.
  Future<Map<String, SignerDevice?>> readable(List<String> walletIds) async {
    final admission = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    try {
      final opened = await SignerDevices.open(
        file: file,
        admission: admission,
        keys: keys,
      );
      final store = (opened as Ok<SignerDevices, SignerDeviceFailure>).value;
      return {
        for (final walletId in walletIds)
          walletId: (await store.read(
            walletId,
          ) as Ok<SignerDevice?, SignerDeviceFailure>).value,
      };
    } finally {
      await admission.close();
    }
  }
}
