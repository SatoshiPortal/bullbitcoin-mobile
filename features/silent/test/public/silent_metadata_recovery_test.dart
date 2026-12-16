import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bwk.dart' show SpNetwork;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:secrets/secrets.dart' show Secret, SecretExtension;
import 'package:silent/metadata.dart';
import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/domain/usecases/create_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/revoke_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/scan_sp_wallet_usecase.dart';
import 'package:silent/src/domain/sp_session_guard.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/data/sp_account_files_repository.dart';
import 'package:silent/src/data/datasources/sp_account_files_datasource.dart';
import 'package:silent/src/data/sp_storage_names.dart';
import 'package:preferences/preferences.dart';

import '../sp_fakes.dart';

class _Wallet extends Mock implements GetSpWalletUsecase {}

class _Create extends Mock implements CreateSpWalletUsecase {}

class _Settings extends Mock implements Preferences {}

class _Documents extends SpAccountFilesDatasource {
  final Directory root;
  bool failClearOnce = false;
  bool failCleanupAfterClear = false;
  bool committed = false;
  bool _clearingFailed = false;
  _Documents(this.root);
  @override
  Future<String> dataDir() async => root.path;

  @override
  Future<void> clearRevocationReceipt() async {
    if (failClearOnce) {
      failClearOnce = false;
      _clearingFailed = true;
      throw const FileSystemException('receipt deletion refused');
    }
    await super.clearRevocationReceipt();
    committed = true;
  }

  @override
  Future<void> deleteAccountDir() async {
    if (failCleanupAfterClear && _clearingFailed) {
      throw const FileSystemException('attempt directory deletion refused');
    }
    await super.deleteAccountDir();
  }
}

class _ReplacementAccount extends FakeSpAccountRepository {
  final Directory directory;
  final bool refuseDispose;
  _ReplacementAccount(this.directory, {required this.refuseDispose})
    : super(hasSessionValue: false);

  @override
  Future<Result<void, SilentFailure>> createFromSecret({
    required BitcoinNetwork network,
    required Secret secret,
    required String blindbitUrl,
    required String electrumUrl,
    int fetchConcurrencyFactor = SpConfig.defaultFetchConcurrencyFactor,
    int matchConcurrencyFactor = SpConfig.defaultMatchConcurrencyFactor,
    int minScanAmountSat = SpConfig.defaultMinScanAmountSat,
    bool notifySetup = true,
  }) async {
    await directory.create();
    return super.createFromSecret(
      network: network,
      secret: secret,
      blindbitUrl: blindbitUrl,
      electrumUrl: electrumUrl,
      fetchConcurrencyFactor: fetchConcurrencyFactor,
      matchConcurrencyFactor: matchConcurrencyFactor,
      minScanAmountSat: minScanAmountSat,
      notifySetup: notifySetup,
    );
  }

  @override
  Future<Result<void, SilentFailure>> dispose() async => refuseDispose
      ? const Err(SilentSessionBusy('still open'))
      : super.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => BullSdk.init());

  for (final (
        scenario,
        complete,
        failClear,
        refuseDispose,
        failCleanup,
        failPostCommitRead,
      )
      in [
        ('after complete revoke', true, false, false, false, false),
        ('refuses partial revoke', false, false, false, false, false),
        (
          'retries after one receipt clear failure',
          true,
          true,
          false,
          false,
          false,
        ),
        ('keeps files if disposal fails', true, true, true, false, false),
        ('refuses retry after partial cleanup', true, true, false, true, false),
        (
          'needs no settings read after commit',
          true,
          false,
          false,
          false,
          true,
        ),
      ]) {
    test('authenticated Silent restore $scenario', () async {
      const network = BitcoinNetwork.mainnet;
      final seed = await spSecret();
      final address = (await seed.silentPayments.publicAddress(
        network: SpNetwork.bitcoin,
      )).fold((v) => v, (_) => fail('Could not derive public test address'));
      final getSecret = MockGetSpSecretUsecase();
      when(() => getSecret.execute(network)).thenAnswer((_) async => Ok(seed));
      final root = await Directory.systemTemp.createTemp('sp-restore-revoked-');
      addTearDown(() => root.delete(recursive: true));
      final accountDirectory = await Directory(
        '${root.path}/${SpStorageNames.accountName}',
      ).create();
      final datasource = _Documents(root)..failCleanupAfterClear = failCleanup;
      final files = SpAccountFilesRepository(files: datasource);
      final account = _ReplacementAccount(
        accountDirectory,
        refuseDispose: refuseDispose,
      );
      addTearDown(account.disposeStreams);
      final config = FakeSpBackendConfigRepository();
      expect(await config.save(spBackendConfig(network: network)), isA<Ok>());
      final guard = SpSessionGuard();
      addTearDown(guard.close);
      if (complete) {
        final revoke = RevokeSpWalletUsecase(
          repository: account,
          files: files,
          guard: guard,
          configRepository: config,
        );
        expect(await revoke.execute(), isA<Ok>());
        expect(await accountDirectory.exists(), isFalse);
      } else {
        expect(await files.writeRevokedSentinel(), isA<Ok>());
      }
      expect((await files.hasRevocation()).fold((v) => v, (_) => null), isTrue);
      final settings = _Settings();
      var postCommitReads = 0;
      when(settings.fetch).thenAnswer((_) async {
        if (failPostCommitRead && datasource.committed) {
          postCommitReads++;
          return const Err(PreferencesReadFailure());
        }
        return const Ok(
          SettingsEntity(
            environment: Environment.mainnet,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'USD',
            isSuperuser: true,
            isDevModeEnabled: true,
          ),
        );
      });
      final gate = FakeSpFeatureGateUsecase();
      final wallet = _Wallet();
      when(wallet.execute).thenAnswer((_) async => const Ok(null));
      final metadata = SilentMetadata(
        gate: gate,
        readDefault: (_) async => Ok(seed.id),
        secret: getSecret,
        wallet: wallet,
        account: account,
        create: CreateSpWalletUsecase(
          guard: guard,
          getSpSecretUsecase: getSecret,
          settingsRepository: settings,
          repository: account,
          files: files,
          configRepository: config,
          scanSpWalletUsecase: ScanSpWalletUsecase(
            getSpFeatureGateUsecase: gate,
            repository: account,
          ),
        ),
      );
      expect(
        await metadata.restore(
          network: network,
          parent: seed.id,
          current: () => false,
          account: (address: address, scanFloor: 0),
        ),
        isA<Err>(),
      );
      expect(account.createCount, 0);
      Future<Result<void, SilentFailure>> restore() => metadata.restore(
        network: network,
        parent: seed.id,
        current: () => true,
        account: (address: address, scanFloor: 0),
      );
      var setupSignals = 0;
      final setup = metadata.setupChanges.listen((_) => setupSignals++);
      addTearDown(setup.cancel);
      if (failClear) {
        datasource.failClearOnce = true;
        expect(await restore(), isA<Err>());
        await Future<void>.delayed(Duration.zero);
        expect(
          (await files.hasRevocation()).fold((v) => v, (_) => null),
          isTrue,
        );
        expect(setupSignals, 0);
        expect(account.hasSession, refuseDispose);
        expect(await accountDirectory.exists(), refuseDispose || failCleanup);
        expect(
          (await config.fetch()).fold((value) => value != null, (_) => null),
          refuseDispose,
        );
        if (refuseDispose || failCleanup) {
          expect(await restore(), isA<Err>());
          expect(account.createCount, 1);
          return;
        }
      }
      final result = await restore();
      if (complete) {
        expect(result, isA<Ok>());
        expect(postCommitReads, 0);
        expect(account.createCount, failClear ? 2 : 1);
        expect(
          (await files.hasRevocation()).fold((v) => v, (_) => null),
          isFalse,
        );
        await Future<void>.delayed(Duration.zero);
        expect(setupSignals, 1);
      } else {
        expect(result, isA<Err>());
        expect(account.createCount, 0);
        expect(
          (await files.hasRevocation()).fold((v) => v, (_) => null),
          isTrue,
        );
      }
    });
  }

  test(
    'only the active default seed can recover its public Silent account',
    () async {
      const network = BitcoinNetwork.mainnet;
      final seed = await spSecret();
      final derived = await seed.silentPayments.publicAddress(
        network: SpNetwork.bitcoin,
      );
      final address = derived.fold(
        (s) => s,
        (failure) => fail('${failure.runtimeType}'),
      );
      final wallet = _Wallet();
      final create = _Create();
      final secret = MockGetSpSecretUsecase();
      when(() => wallet.execute()).thenAnswer(
        (_) async => Ok(
          SilentWallet(
            network: network,
            spAddress: address,
            balance: SilentBalance(
              confirmedSat: Sats.zero,
              totalUnifiedSat: Sats.zero,
            ),
            isScanning: false,
            lastScannedHeight: 999,
          ),
        ),
      );
      when(() => secret.execute(network)).thenAnswer((_) async => Ok(seed));
      final metadata = SilentMetadata(
        gate: FakeSpFeatureGateUsecase(),
        readDefault: (_) async => Ok(seed.id),
        secret: secret,
        wallet: wallet,
        account: FakeSpAccountRepository(),
        create: create,
      );
      final captured = await metadata.capture(
        network: network,
        parent: seed.id,
        current: () => true,
      );
      final record = captured.fold(
        (v) => v,
        (failure) => fail('${failure.runtimeType}'),
      );
      if (record == null) fail('The configured account must be captured');
      expect(record.address, address);
      expect(record.scanFloor, 0);
      final other = await metadata.capture(
        network: network,
        parent: Fingerprint('deadbeef'),
        current: () => true,
      );
      expect(other.fold((v) => v, (_) => fail('Unexpected failure')), isNull);
      expect(
        await metadata.restore(
          network: network,
          parent: seed.id,
          current: () => true,
          account: record,
        ),
        isA<Ok>(),
      );
      expect(
        await metadata.restore(
          network: network,
          parent: seed.id,
          current: () => true,
          account: (address: 'other', scanFloor: 0),
        ),
        isA<Err>(),
      );
      expect(
        await metadata.restore(
          network: network,
          parent: seed.id,
          current: () => false,
          account: record,
        ),
        isA<Err>(),
      );
      verifyZeroInteractions(create);
    },
  );
}
