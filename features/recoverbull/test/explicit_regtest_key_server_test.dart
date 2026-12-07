import 'package:bull_recoverbull/src/data/backup_metadata_repository_impl.dart';
import 'package:bull_recoverbull/src/data/database/recoverbull_database.dart';
import 'package:bull_recoverbull/src/data/key_server_session_repository_impl.dart';
import 'package:bull_recoverbull/src/domain/entities/backup_settings.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_permission_port.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_route_port.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_server_url.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/open_key_server_usecase.dart';
import 'package:bull_tor/tor.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

/// An explicit HTTPS origin accepted by the regtest endpoint parser. The
/// RecoverBull runtime must accept the same configured transport.
const _explicit = 'https://keyserver.example';

void main() {
  late RecoverBullDatabase database;

  setUp(() async {
    database = RecoverBullDatabase.forTesting(NativeDatabase.memory());
    await database.forceOpen();
  });
  tearDown(() => database.close());

  BackupMetadataRepositoryImpl configured({
    BitcoinNetwork network = BitcoinNetwork.regtest,
  }) => BackupMetadataRepositoryImpl.configured(
    database,
    permission: _HostedPermission(network),
  );

  Future<BackupSettings> settingsOf(
    BackupMetadataRepositoryImpl metadata,
  ) async => switch (await metadata.settings()) {
    Ok(:final value) => value,
    Err(:final failure) => fail('settings failed: $failure'),
  };

  test('an explicit regtest HTTPS key server yields backup settings', () async {
    final settings = await settingsOf(configured());
    expect(settings.server.toString(), _explicit);
    expect(settings.network, BitcoinNetwork.regtest);
    expect(settings.permissionGranted, isTrue);
  });

  test('the normal flow opens the explicit regtest HTTPS key server', () async {
    final metadata = configured();
    final routes = _Routes();
    final sessions = KeyServerSessionRepositoryImpl(
      routes,
      const TorHttpClientFactory(),
    );
    final expected = await settingsOf(metadata);
    final opened = await OpenKeyServerUsecase(
      metadata,
      sessions,
    ).execute(expected: expected);
    final server = switch (opened) {
      Ok(:final value) => value,
      Err(:final failure) => fail('open failed: $failure'),
    };
    await server.close();
    expect(routes.opens, 1);
  });

  for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.testnet]) {
    test('$network never accepts an HTTPS key server', () async {
      expect(
        isValidRecoverBullServerUrl(Uri.parse(_explicit), network: network),
        isFalse,
      );
      final metadata = configured(network: network);
      expect(
        await metadata.settings(),
        isA<Err<BackupSettings, RecoverBullFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<VaultInvalidFailure>(),
        ),
        reason: 'a refused endpoint is a recoverable failure, not an Error',
      );
      final routes = _Routes();
      final sessions = KeyServerSessionRepositoryImpl(
        routes,
        const TorHttpClientFactory(),
      );
      expect(
        await sessions.open(Uri.parse(_explicit), network: network),
        isA<Err<KeyServerRepository, RecoverBullFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<VaultInvalidFailure>(),
        ),
      );
      expect(routes.opens, 0, reason: 'an invalid server never opens Tor');
    });
  }

  test('an unresolved network keeps the onion-only policy', () {
    expect(isValidRecoverBullServerUrl(Uri.parse(_explicit)), isFalse);
  });
}

final class _HostedPermission implements RecoverBullPermissionPort {
  final BitcoinNetwork network;

  const _HostedPermission(this.network);

  @override
  Future<Result<RecoverBullEndpointConsent, RecoverBullFailure>>
  readPermission() async => Ok((
    server: Uri.parse(_explicit),
    network: network,
    granted: true,
    revision: 0,
  ));

  @override
  Future<Result<void, RecoverBullFailure>> savePermission(
    Uri server,
    bool granted,
  ) async => const Ok(null);
}

final class _Routes implements RecoverBullRoutePort {
  int opens = 0;

  @override
  Future<Result<RecoverBullRoute, RecoverBullFailure>> open({
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async {
    opens++;
    return Ok(
      RecoverBullRoute(
        TorRoute(
          source: TorSource.embedded,
          endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9050),
          evidence: TorReadinessEvidence.embeddedBootstrap,
        ),
        () async {},
      ),
    );
  }

  @override
  bool get snowflakeAvailable => true;

  @override
  Stream<TorConnectionState> watch() => const Stream.empty();
}
