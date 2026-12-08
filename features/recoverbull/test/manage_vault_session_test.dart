import 'dart:async';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/src/domain/repositories/attempt_monitoring_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/backup_metadata_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_session_repository.dart';
import 'package:file_system/file_system.dart';
import 'package:bull_recoverbull/src/domain/repositories/vault_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/complete_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_and_store_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/fetch_vault_key_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_vault_session_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/open_key_server_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/save_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/test_vault_usecase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late _Sessions sessions;
  late ManageVaultSessionUsecase session;

  setUp(() {
    sessions = _Sessions();
    final metadata = _Metadata();
    final monitoring = _Monitoring();
    final fetch = FetchVaultKeyUsecase(monitoring);
    final complete = CompleteVaultUsecase(
      TestVaultUsecase(_Vaults(), _Wallets()),
      RestoreVaultUsecase(_Vaults(), _Wallets()),
      null,
      null,
    );
    session = ManageVaultSessionUsecase(
      metadata,
      OpenKeyServerUsecase(metadata, sessions),
      fetch,
      CreateAndStoreVaultUsecase(
        CreateVaultUsecase(_Vaults(), _Wallets()),
        SaveVaultUsecase(_Files(), _Drive()),
        metadata,
        monitoring,
        fetch,
      ),
      complete,
    );
  });

  test('a dead local Tor session is replaced on the next action', () async {
    sessions.next = [
      _Server(
        const Err(
          KeyServerFailure(
            KeyServerFailureKind.unavailable,
            cause: KeyServerUnreachableCause.proxyGone,
          ),
        ),
      ),
      _Server(const Ok(null)),
    ];

    expect(await session.connect(), isA<Err<void, RecoverBullFailure>>());
    expect(sessions.opened.single.closed, isTrue);

    expect(await session.connect(), isA<Ok<void, RecoverBullFailure>>());
    expect(sessions.opened, hasLength(2));
    await session.close();
  });

  test('a server outage keeps the session for Retry', () async {
    sessions.next = [
      _Server(
        const Err(
          KeyServerFailure(
            KeyServerFailureKind.timeout,
            cause: KeyServerUnreachableCause.circuitTimeout,
          ),
        ),
      ),
    ];

    await session.connect();
    expect(sessions.opened.single.closed, isFalse);
    await session.close();
  });

  group('a connect superseded by Snowflake', () {
    late _GatedSessions gated;
    late ManageVaultSessionUsecase flow;

    setUp(() {
      gated = _GatedSessions();
      flow = _flow(gated);
    });

    for (final firstOpenFirst in [true, false]) {
      test(
        'closes every handle once when the flow closes '
        '(first open completes ${firstOpenFirst ? 'first' : 'last'})',
        () async {
          final older = flow.connect();
          await pumpEventQueue();
          final newer = flow.connect(viaSnowflake: true);
          await pumpEventQueue();
          expect(gated.opens, hasLength(2));

          final closing = flow.close();
          final order = firstOpenFirst ? [0, 1] : [1, 0];
          for (final index in order) {
            gated.complete(index);
            await pumpEventQueue();
          }
          await closing;
          await older;
          await newer;

          expect(gated.servers.map((server) => server.closes), [1, 1]);
        },
      );
    }

    test('does not supersede an operation that is not a connect', () async {
      final verifying = flow.verificationKey(
        vault: EncryptedVault(
          id: '11' * 32,
          salt: '22' * 16,
          ciphertext: List.filled(64, 0),
          createdAt: DateTime.utc(2026),
        ),
        password: 'test password',
      );
      await pumpEventQueue();
      expect(gated.opens, hasLength(1));

      final result = await flow.connect(viaSnowflake: true);

      expect(result, isA<Err<void, RecoverBullFailure>>());
      expect(
        (result as Err<void, RecoverBullFailure>).failure,
        isA<VaultContextChangedFailure>(),
      );
      expect(
        gated.opens,
        hasLength(1),
        reason: 'the operation was not touched',
      );
      final closing = flow.close();
      gated.complete(0);
      await closing;
      await verifying;
      expect(gated.servers.single.closes, 1);
    });
  });
}

ManageVaultSessionUsecase _flow(KeyServerSessionRepository sessions) {
  final metadata = _Metadata();
  final monitoring = _Monitoring();
  final fetch = FetchVaultKeyUsecase(monitoring);
  return ManageVaultSessionUsecase(
    metadata,
    OpenKeyServerUsecase(metadata, sessions),
    fetch,
    CreateAndStoreVaultUsecase(
      CreateVaultUsecase(_Vaults(), _Wallets()),
      SaveVaultUsecase(_Files(), _Drive()),
      metadata,
      monitoring,
      fetch,
    ),
    CompleteVaultUsecase(
      TestVaultUsecase(_Vaults(), _Wallets()),
      RestoreVaultUsecase(_Vaults(), _Wallets()),
      null,
      null,
    ),
  );
}

final class _GatedSessions implements KeyServerSessionRepository {
  final List<Completer<void>> opens = [];
  final List<_Server> servers = [];

  void complete(int index) => opens[index].complete();

  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    BitcoinNetwork? network,
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async {
    final gate = Completer<void>();
    opens.add(gate);
    final handle = _Server(const Ok(null));
    servers.add(handle);
    await gate.future;
    return Ok(handle);
  }
}

final class _Server extends Fake implements KeyServerRepository {
  final Result<void, RecoverBullFailure> answer;
  bool closed = false;
  int closes = 0;

  _Server(this.answer);

  @override
  Future<Result<void, RecoverBullFailure>> probe() async => answer;

  @override
  Future<void> close() async {
    closed = true;
    closes++;
  }
}

final class _Sessions implements KeyServerSessionRepository {
  List<_Server> next = [];
  final List<_Server> opened = [];

  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    BitcoinNetwork? network,
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async {
    final session = next.removeAt(0);
    opened.add(session);
    return Ok(session);
  }
}

final class _Metadata extends Fake implements BackupMetadataRepository {
  @override
  Future<Result<BackupSettings, RecoverBullFailure>> settings() async => Ok(
    BackupSettings(
      server: Uri.parse(
        'http://5m7enm5y77tdgmaf3d5xuwa5c7fjma7v5ljtwxu4q5jtq6b5utspmpyd.onion',
      ),
      permissionGranted: true,
      monitoringEnabled: false,
      generation: 1,
    ),
  );
}

final class _Monitoring extends Fake implements AttemptMonitoringRepository {}

final class _Files extends Fake implements FileSystem {}

final class _Drive extends Fake implements GoogleDriveRepository {}

final class _Vaults extends Fake implements VaultRepository {}

final class _Wallets extends Fake implements RecoverBullWalletPort {}
