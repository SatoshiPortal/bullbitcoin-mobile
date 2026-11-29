import 'dart:typed_data';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/src/data/passkey_password_deriver.dart';
import 'package:bull_recoverbull/src/domain/entities/attempt_observation.dart';
import 'package:bull_recoverbull/src/domain/entities/backup_monitoring.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_key_fetch.dart';
import 'package:bull_recoverbull/src/domain/passkey_password_port.dart';
import 'package:bull_recoverbull/src/domain/passkey_port.dart';
import 'package:bull_recoverbull/src/domain/repositories/attempt_monitoring_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/backup_metadata_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_session_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/vault_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/complete_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_and_store_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/test_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/fetch_vault_key_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_vault_session_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/open_key_server_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/save_vault_usecase.dart';
import 'package:file_system/file_system.dart';
import 'package:flutter_test/flutter_test.dart';

/// The relying party this build is configured with.
const _buildRpId = 'passkey-demo.ethicnology.com';

const _credentialId = [9, 8, 7, 6, 255];

List<int> get _prfSalt => List.generate(32, (index) => 255 - index);

void main() {
  final context = VaultContext(
    fingerprint: Fingerprint('73c5da0a'),
    network: BitcoinNetwork.regtest,
  );
  final settings = BackupSettings(
    server: Uri.parse('http://fixture.onion'),
    permissionGranted: true,
    monitoringEnabled: false,
    generation: 1,
  );
  late List<String> events;
  late _Passkeys passkeys;
  late _Server server;
  late ManageVaultSessionUsecase session;

  EncryptedVault vaultWith({String rpId = _buildRpId}) => EncryptedVault(
    id: 'abababababababababababababababababababababababababababababababab',
    salt: 'cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd',
    ciphertext: List.filled(64, 42),
    createdAt: DateTime.fromMillisecondsSinceEpoch(123456),
    derivationPath: "1608'/0'/1'",
    passkey: VaultPasskey(
      rpId: rpId,
      credentialId: _credentialId,
      prfSalt: _prfSalt,
    ),
  );

  setUp(() {
    events = [];
    passkeys = _Passkeys(events);
    server = _Server(events);
    final metadata = _Metadata(events, settings);
    final monitoring = _Monitoring(events);
    final fetch = FetchVaultKeyUsecase(monitoring);
    session = ManageVaultSessionUsecase(
      metadata,
      OpenKeyServerUsecase(metadata, _Sessions(events, server)),
      fetch,
      CreateAndStoreVaultUsecase(
        CreateVaultUsecase(_Vaults(), _Wallets(context)),
        SaveVaultUsecase(_Files(), _Drive()),
        metadata,
        monitoring,
        fetch,
      ),
      CompleteVaultUsecase(
        TestVaultUsecase(_Vaults(), _Wallets(context)),
        RestoreVaultUsecase(_Vaults(), _Wallets(context)),
        null,
        null,
      ),
      passkeys: passkeys,
      passkeyPasswords: _Passwords(events),
    );
  });

  test('one authenticate with the stored parameters, then the same fetch', () async {
    final vault = vaultWith();
    final expected = const PasskeyPasswordDeriver().derive(
      Uint8List.fromList(List.filled(32, 7)),
      vault,
    );
    final result = await session.verificationKeyWithPasskey(vault: vault);
    expect(result, isA<Ok>());
    expect(passkeys.authenticated, hasLength(1));
    final used = passkeys.authenticated.single;
    expect(used.rpId, _buildRpId);
    expect(used.credentialId, _credentialId);
    expect(used.prfSalt, _prfSalt);
    // The ceremony and the derivation come first; the network is touched once.
    expect(events.take(2), ['authenticate', 'derive']);
    expect(events.where((event) => event == 'open'), hasLength(1));
    expect(events.where((event) => event == 'fetch'), hasLength(1));
    expect(events.indexOf('derive'), lessThan(events.indexOf('open')));
    expect(server.passwords.single, expected);
    expect(passkeys.lastPrf, everyElement(0));
  });

  test('a vault without passkey metadata never reaches the platform', () async {
    final legacy = EncryptedVault(
      id: 'abababababababababababababababababababababababababababababababab',
      salt: 'cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd',
      ciphertext: List.filled(64, 42),
      createdAt: DateTime.fromMillisecondsSinceEpoch(123456),
    );
    final result = await session.verificationKeyWithPasskey(vault: legacy);
    expect(
      (result
              as Err<
                ({VaultKey key, BackupSettings settings}),
                RecoverBullFailure
              >)
          .failure,
      isA<VaultPasskeyUnavailableFailure>(),
    );
    expect(passkeys.authenticateCalls, 0);
    expect(events, isEmpty);
  });

  test('a foreign relying party is refused before the platform', () async {
    final result = await session.verificationKeyWithPasskey(
      vault: vaultWith(rpId: 'other.example.com'),
    );
    expect(
      (result
              as Err<
                ({VaultKey key, BackupSettings settings}),
                RecoverBullFailure
              >)
          .failure,
      isA<VaultPasskeyUnavailableFailure>(),
    );
    expect(passkeys.authenticateCalls, 0);
    expect(events, isEmpty);
  });

  test('cancellation stays typed and never touches the server', () async {
    passkeys.cancelled = true;
    final result = await session.verificationKeyWithPasskey(vault: vaultWith());
    expect(
      (result
              as Err<
                ({VaultKey key, BackupSettings settings}),
                RecoverBullFailure
              >)
          .failure,
      isA<VaultCancelledFailure>(),
    );
    expect(events, ['authenticate']);
    expect(server.passwords, isEmpty);
  });

  test(
    'a wrong-length PRF is refused, erased and kept off the network',
    () async {
      passkeys.prfLength = 31;
      final result = await session.verificationKeyWithPasskey(
        vault: vaultWith(),
      );
      expect(
        (result
                as Err<
                  ({VaultKey key, BackupSettings settings}),
                  RecoverBullFailure
                >)
            .failure,
        isA<VaultPasskeyUnavailableFailure>(),
      );
      expect(passkeys.lastPrf, everyElement(0));
      expect(events, ['authenticate']);
      expect(server.passwords, isEmpty);
    },
  );

  test('a legacy vault still reports passkeys as unavailable', () {
    expect(
      session.offersPasskeyFor(
        EncryptedVault(
          id: 'abababababababababababababababababababababababababababababababab',
          salt: 'cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd',
          ciphertext: List.filled(64, 42),
          createdAt: DateTime.fromMillisecondsSinceEpoch(123456),
        ),
      ),
      isFalse,
    );
    expect(session.offersPasskeyFor(vaultWith()), isTrue);
    expect(
      session.offersPasskeyFor(vaultWith(rpId: 'other.example.com')),
      isFalse,
    );
  });
}

final class _Passkeys implements PasskeyPort {
  final List<String> events;
  final List<VaultPasskey> authenticated = [];
  Uint8List lastPrf = Uint8List(0);
  bool cancelled = false;
  int prfLength = 32;
  int authenticateCalls = 0;

  _Passkeys(this.events);

  @override
  String get rpId => _buildRpId;

  @override
  Future<Result<({VaultPasskey passkey, Uint8List prf}), RecoverBullFailure>>
  register({required String userId}) async =>
      const Err(VaultPasskeyUnavailableFailure());

  @override
  Future<Result<Uint8List, RecoverBullFailure>> authenticate(
    VaultPasskey passkey,
  ) async {
    events.add('authenticate');
    authenticateCalls++;
    if (cancelled) return const Err(VaultCancelledFailure());
    authenticated.add(passkey);
    lastPrf = Uint8List.fromList(List.filled(prfLength, 7));
    return Ok(lastPrf);
  }
}

final class _Passwords implements PasskeyPasswordPort {
  final List<String> events;
  _Passwords(this.events);

  @override
  String derive(Uint8List prf, EncryptedVault vault) {
    events.add('derive');
    return const PasskeyPasswordDeriver().derive(prf, vault);
  }
}

final class _Metadata extends Fake implements BackupMetadataRepository {
  final List<String> events;
  final BackupSettings current;
  _Metadata(this.events, this.current);

  @override
  Future<Result<BackupSettings, RecoverBullFailure>> settings() async {
    events.add('settings');
    return Ok(current);
  }
}

final class _Sessions extends Fake implements KeyServerSessionRepository {
  final List<String> events;
  final KeyServerRepository server;
  _Sessions(this.events, this.server);

  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async {
    events.add('open');
    return Ok(this.server);
  }
}

final class _Server extends Fake implements KeyServerRepository {
  final List<String> events;
  final List<String> passwords = [];
  _Server(this.events);

  @override
  Duration get operationTimeout => const Duration(minutes: 1);

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetch(
    EncryptedVault vault,
    String password,
  ) async {
    events.add('fetch');
    passwords.add(password);
    return Ok(VaultKeyFetch(VaultKey('42' * 32), null));
  }

  @override
  Future<void> close() async {}
}

final class _Monitoring extends Fake implements AttemptMonitoringRepository {
  final List<String> events;
  _Monitoring(this.events);

  @override
  Future<Result<OwnBackupOperation, RecoverBullFailure>> begin(
    BackupSettings settings,
    EncryptedVault vault,
  ) async {
    events.add('begin');
    return Ok(OwnBackupOperation(1, settings));
  }

  @override
  Future<Result<void, RecoverBullFailure>> complete(
    OwnBackupOperation operation, {
    AttemptObservation? observation,
    bool lockout = false,
    bool trashed = false,
  }) async {
    events.add('complete');
    return const Ok(null);
  }
}

final class _Vaults extends Fake implements VaultRepository {}

final class _Wallets extends Fake implements RecoverBullWalletPort {
  final VaultContext context;
  _Wallets(this.context);
}

final class _Files extends Fake implements FileSystem {}

final class _Drive extends Fake implements GoogleDriveRepository {}
