import 'dart:io';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/src/data/database/recoverbull_database.dart';
import 'package:bull_recoverbull/src/data/database/recoverbull_storage.dart';
import 'package:bull_recoverbull/src/data/database/recoverbull_wallet_backups.dart'
    show RecoverBullWalletBackupsConnection;
import 'package:bull_recoverbull/src/public/recoverbull_runtime.dart';
import 'package:bull_recoverbull/storage.dart';
import 'package:bull_recoverbull/testing.dart';
import 'package:bull_tor/tor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart' show Failure;
import 'package:secrets/secrets.dart' as custody;
import 'package:secrets/testing.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import 'support/inventory.dart';

const _fingerprint = '73c5da0a';

/// The runtime reuses the connection the wallet inventory already holds on
/// the same file instead of opening a second worker and connection.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late RecoverBullWalletBackups backups;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('rb-storage-reuse-');
    addTearDown(() => directory.delete(recursive: true));
    File file(String name) => File('${directory.path}/$name.sqlite');
    FakeSecureStoragePlatform().install();
    final cutover = recoverBullCutoverForTesting(
      file: file('recoverbull'),
      standalone: file('standalone'),
    );
    final legacy = LegacySourceStore(
      source: LegacySource(file('legacy'), SqliteDatabase.currentSchemaVersion),
      create: SqliteDatabase.new,
    );
    final participants = [cutover.participant];
    final admission = _ok(
      await StorageCutover(
        directory: Directory('${directory.path}/coordination'),
        legacy: legacy,
        expectedOwners: {cutover.ownerId},
        participants: participants,
      ).prepare(),
    );
    addTearDown(admission.close);
    backups = _ok(
      await RecoverBullWalletBackups.open(
        cutover: cutover,
        admission: admission,
        legacy: legacy.source,
      ),
    );
    addTearDown(backups.close);
  });

  test(
    'storage borrows the inventory connection and never closes it',
    () async {
      final storage = RecoverBullStorage.borrowing(backups);
      final database = await storage.open();
      expect(identical(database, backups.connection), isTrue);
      expect(storage.isTemporary, isFalse);

      await storage.dispose();
      expect(_ok(await backups.read('missing')), isNull);
    },
  );

  test(
    'a failed durable open fails over once to the store it owns and closes',
    () async {
      final future = File('${directory.path}/future.sqlite');
      final seed = sqlite3.open(future.path);
      // A schema newer than this build refuses the open and keeps the file.
      seed.userVersion = RecoverBullDatabase.schema + 1;
      seed.close();
      final original = await future.readAsBytes();

      final storage = recoverBullStorageForTesting(future.path);
      await expectLater(storage.open(), throwsA(anything));
      expect(storage.unavailableFailure, isNotNull);
      expect(storage.isTemporary, isFalse);
      expect(await future.readAsBytes(), original);

      final temporary = await storage.openTemporary();
      expect(storage.isTemporary, isTrue);
      expect(identical(await storage.open(), temporary), isTrue);
      await expectLater(storage.openTemporary(), throwsStateError);

      await storage.dispose();
      expect(storage.open, throwsStateError);
      // Disposing closes the store this storage owns.
      await expectLater(
        temporary.customSelect('SELECT 1').get(),
        throwsA(anything),
      );
    },
  );

  test(
    'runtime reads the inventory writes and leaves it open on dispose',
    () async {
      final owners = _Owners();
      FakeSecureStoragePlatform().install();
      final fixture = await VaultInventoryFixture.open();
      final runtime = await RecoverBullRuntime.open(
        secrets: custody.Secrets(
          authority: fixture.authority,
          scratchDirectory: () async => directory.path,
        ),
        inventory: fixture.inventory,
        wallets: owners,
        environment: owners,
        permission: owners,
        routes: _Routes(),
        clients: const TorHttpClientFactory(),
        backups: backups,
      );
      _ok(
        await writeWalletBackupForTesting(backups, (
          walletId: 'wallet',
          secretFingerprint: _fingerprint,
          encryptedVaultTested: true,
          physicalBackupTested: false,
          latestEncryptedBackup: 42,
          latestPhysicalBackup: null,
        )),
      );

      final projection = _ok(
        await runtime.backupProjection(Fingerprint(_fingerprint)),
      );
      expect(projection.encryptedVaultTested, isTrue);
      expect(projection.latestEncryptedBackup, 42);

      await runtime.dispose();
      expect(_ok(await backups.read('wallet'))?.latestEncryptedBackup, 42);
    },
  );
}

T _ok<T, F extends Failure>(Result<T, F> result) => result.fold(
  (value) => value,
  (failure) => fail('Unexpected ${failure.runtimeType}'),
);

final class _Routes implements RecoverBullRoutePort {
  @override
  Future<Result<RecoverBullRoute, RecoverBullFailure>> open({
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async => const Err(RecoverBullUnexpectedFailure());

  @override
  Stream<TorConnectionState> watch() => const Stream.empty();

  @override
  bool get snowflakeAvailable => false;
}

final class _Owners
    implements
        RecoverBullWalletPort,
        RecoverBullEnvironmentPort,
        RecoverBullPermissionPort {
  @override
  Future<Result<VaultContext?, RecoverBullFailure>> currentDefault() async =>
      const Ok(null);

  @override
  Future<Result<VaultContext, RecoverBullFailure>> restoreDefaults(
    VaultContext requested,
  ) async => Ok(requested);

  @override
  Future<Result<BitcoinNetwork, RecoverBullFailure>> currentNetwork() async =>
      const Ok(BitcoinNetwork.testnet);

  @override
  Stream<void> get networkChanges => const Stream.empty();

  @override
  Future<Result<RecoverBullEndpointConsent, RecoverBullFailure>>
  readPermission() async => const Err(RecoverBullUnexpectedFailure());

  @override
  Future<Result<void, RecoverBullFailure>> savePermission(
    Uri server,
    bool granted,
  ) async => const Err(RecoverBullUnexpectedFailure());
}
