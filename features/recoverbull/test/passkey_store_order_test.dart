import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/src/data/passkey_password_deriver.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_provider.dart';
import 'package:bull_recoverbull/src/domain/passkey_password_port.dart';
import 'package:bull_recoverbull/src/domain/passkey_port.dart';
import 'package:bull_recoverbull/src/domain/repositories/attempt_monitoring_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/backup_metadata_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/vault_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_and_store_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/fetch_vault_key_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/save_vault_usecase.dart';
import 'package:convert/convert.dart' as convert;
import 'package:file_system/file_system.dart';
import 'package:flutter_test/flutter_test.dart';

const _sealedId =
    'abababababababababababababababababababababababababababababababab';
const _sealedSalt = 'cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd';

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
  late _Monitoring monitoring;
  late _Files files;
  late CreateAndStoreVaultUsecase usecase;

  setUp(() {
    events = [];
    passkeys = _Passkeys(events);
    server = _Server(events);
    monitoring = _Monitoring(events);
    files = _Files(events);
    final metadata = _Metadata(events, settings);
    usecase = CreateAndStoreVaultUsecase(
      CreateVaultUsecase(_Vaults(events), _Wallets(context)),
      SaveVaultUsecase(files, _Drive()),
      metadata,
      monitoring,
      FetchVaultKeyUsecase(monitoring),
    );
  });

  Future<Result<VaultCompletion, RecoverBullFailure>> create() =>
      usecase.executeWithPasskey(
        settings: settings,
        server: server,
        provider: VaultProvider.customLocation,
        passkeys: passkeys,
        passwords: _Passwords(events),
      );

  test(
    'seals, registers once with the backup id, then stores and saves',
    () async {
      expect(await create(), isA<Ok<VaultCompletion, RecoverBullFailure>>());
      expect(events, [
        'seal',
        'register',
        'derive',
        'monitoring',
        'settings',
        'store',
        'save',
        'markStored',
      ]);
      expect(passkeys.authenticateCalls, 0);
      expect(passkeys.registerCalls, 1);
      expect(
        passkeys.userIds.single,
        base64Url.encode(convert.hex.decode(_sealedId)),
      );
      expect(server.stored?.id, _sealedId);
      expect(files.saved.single.id, _sealedId);
      final passkey = server.stored?.passkey;
      expect(passkey?.rpId, _Passkeys._rpId);
      expect(passkey?.credentialId, _Passkeys.credentialId);
      expect(passkey?.prfSalt, _Passkeys.prfSalt);
      expect(files.saved.single.passkey?.credentialId, _Passkeys.credentialId);
      expect(passkeys.lastPrf, everyElement(0));
    },
  );

  test(
    'missing PRF result leaves no monitoring, server or file effect',
    () async {
      passkeys.failRegister = true;
      final result = await create();
      expect(
        (result as Err<VaultCompletion, RecoverBullFailure>).failure,
        isA<VaultPasskeyUnavailableFailure>(),
      );
      expect(events, ['seal', 'register']);
      expect(passkeys.registerCalls, 1);
      expect(passkeys.authenticateCalls, 0);
    },
  );

  test('wrong PRF length is refused and erased before any effect', () async {
    passkeys.prfLength = 31;
    final result = await create();
    expect(
      (result as Err<VaultCompletion, RecoverBullFailure>).failure,
      isA<VaultPasskeyUnavailableFailure>(),
    );
    expect(events, ['seal', 'register']);
    expect(passkeys.lastPrf, everyElement(0));
    expect(passkeys.registerCalls, 1);
  });

  test('cancelled registration is typed and has no second call', () async {
    passkeys.cancelled = true;
    final result = await create();
    expect(
      (result as Err<VaultCompletion, RecoverBullFailure>).failure,
      isA<VaultCancelledFailure>(),
    );
    expect(events, ['seal', 'register']);
    expect(passkeys.registerCalls, 1);
    expect(passkeys.authenticateCalls, 0);
    expect(server.stored, isNull);
    expect(files.saved, isEmpty);
  });

  test('closure during registration erases the late PRF and stops', () async {
    final wait =
        Completer<
          Result<({VaultPasskey passkey, Uint8List prf}), RecoverBullFailure>
        >();
    passkeys.wait = wait.future;
    final pending = create();
    await passkeys.started.future;
    usecase.close();
    final late = Uint8List.fromList(List.filled(32, 7));
    wait.complete(Ok((passkey: passkeys.metadata(), prf: late)));
    expect(await pending, isA<Err<VaultCompletion, RecoverBullFailure>>());
    expect(late, everyElement(0));
    expect(events, ['seal', 'register']);
    expect(server.stored, isNull);
    expect(files.saved, isEmpty);
  });

  test(
    'provider retry reuses the sealed passkey vault without ceremonies',
    () async {
      files.failOnce = true;
      expect(await create(), isA<Err<VaultCompletion, RecoverBullFailure>>());
      expect(usecase.hasPendingProviderSave, isTrue);
      expect(
        await usecase.retryProviderSave(),
        isA<Ok<VaultCompletion, RecoverBullFailure>>(),
      );
      expect(passkeys.registerCalls, 1);
      expect(passkeys.authenticateCalls, 0);
      expect(events.where((event) => event == 'store'), hasLength(1));
      expect(events.where((event) => event == 'save'), hasLength(2));
      expect(files.saved.single.id, _sealedId);
      expect(files.saved.single.passkey, isNotNull);
    },
  );
}

final class _Passkeys implements PasskeyPort {
  static const _rpId = 'passkey-demo.ethicnology.com';
  static const credentialId = [1, 2, 3, 4, 255];

  final List<String> events;
  final List<String> userIds = [];
  Uint8List lastPrf = Uint8List(0);
  final started = Completer<void>();
  bool failRegister = false;
  bool cancelled = false;
  int prfLength = 32;
  Future<Result<({VaultPasskey passkey, Uint8List prf}), RecoverBullFailure>>?
  wait;

  _Passkeys(this.events);

  int registerCalls = 0;
  int authenticateCalls = 0;

  static List<int> get prfSalt => List.generate(32, (index) => index);

  VaultPasskey metadata() =>
      VaultPasskey(rpId: rpId, credentialId: credentialId, prfSalt: prfSalt);

  @override
  String get rpId => _rpId;

  @override
  Future<Result<({VaultPasskey passkey, Uint8List prf}), RecoverBullFailure>>
  register({required String userId}) async {
    events.add('register');
    registerCalls++;
    userIds.add(userId);
    if (!started.isCompleted) started.complete();
    if (cancelled) return const Err(VaultCancelledFailure());
    if (failRegister) return const Err(VaultPasskeyUnavailableFailure());
    final pending = wait;
    if (pending != null) return pending;
    return Ok((passkey: metadata(), prf: issue()));
  }

  /// A fresh PRF buffer per ceremony, so the test sees the caller's erasure.
  Uint8List issue() {
    lastPrf = Uint8List.fromList(List.filled(prfLength, 7));
    return lastPrf;
  }

  @override
  Future<Result<Uint8List, RecoverBullFailure>> authenticate(
    VaultPasskey passkey,
  ) async {
    events.add('authenticate');
    authenticateCalls++;
    return Ok(issue());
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

final class _Wallets extends Fake implements RecoverBullWalletPort {
  final VaultContext context;
  _Wallets(this.context);

  @override
  Future<Result<VaultContext?, RecoverBullFailure>> currentDefault() async =>
      Ok(context);
}

final class _Vaults extends Fake implements VaultRepository {
  final List<String> events;
  _Vaults(this.events);

  @override
  Future<Result<VaultBackup, RecoverBullFailure>> create(
    VaultContext context,
  ) async {
    events.add('seal');
    return Ok(
      VaultBackup(
        vault: EncryptedVault(
          id: _sealedId,
          salt: _sealedSalt,
          ciphertext: List.filled(64, 42),
          createdAt: DateTime.fromMillisecondsSinceEpoch(123456),
          derivationPath: "1608'/0'/1'",
        ),
        key: VaultKey('42' * 32),
        context: context,
      ),
    );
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

  @override
  Future<Result<void, RecoverBullFailure>> markStored(
    VaultContext context,
    EncryptedVault vault,
  ) async {
    events.add('markStored');
    return const Ok(null);
  }
}

final class _Monitoring extends Fake implements AttemptMonitoringRepository {
  final List<String> events;
  _Monitoring(this.events);

  @override
  Future<Result<void, RecoverBullFailure>> register(
    BackupSettings settings,
    EncryptedVault vault,
  ) async {
    events.add('monitoring');
    return const Ok(null);
  }
}

final class _Server extends Fake implements KeyServerRepository {
  final List<String> events;
  EncryptedVault? stored;
  _Server(this.events);

  @override
  Duration get operationTimeout => const Duration(minutes: 1);

  @override
  Future<Result<void, RecoverBullFailure>> store(
    EncryptedVault vault,
    String password,
    VaultKey key,
  ) async {
    events.add('store');
    stored = vault;
    return const Ok(null);
  }

  @override
  Future<void> close() async {}
}

final class _Files extends Fake implements FileSystem {
  final List<String> events;
  final List<EncryptedVault> saved = [];
  bool failOnce = false;
  _Files(this.events);

  @override
  Future<Result<bool, FileSystemFailure>> save({
    required String filename,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async {
    events.add('save');
    if (failOnce) {
      failOnce = false;
      return const Err(FileSystemSaveFailure());
    }
    final document = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    saved.add(
      EncryptedVault(
        id: document['id'] as String,
        salt: document['salt'] as String,
        ciphertext: base64.decode(document['ciphertext'] as String),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          document['created_at'] as int,
        ),
        derivationPath: document['path'] as String?,
        passkey: _passkeyFrom(document['passkey']),
      ),
    );
    return const Ok(true);
  }

  static VaultPasskey? _passkeyFrom(Object? block) {
    if (block is! Map<String, dynamic>) return null;
    List<int> decode(Object? value) =>
        base64Url.decode(base64Url.normalize(value as String));
    return VaultPasskey(
      rpId: block['rp_id'] as String,
      credentialId: decode(block['credential_id']),
      prfSalt: decode(block['prf_salt']),
    );
  }
}

final class _Drive extends Fake implements GoogleDriveRepository {}
