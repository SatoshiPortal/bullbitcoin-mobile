import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backup_storage/backup_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/testing.dart';
import 'package:bull_recoverbull/src/data/datasources/google_drive_datasource.dart';
import 'package:bull_recoverbull/src/data/secrets_vault_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_backup_settings_usecase.dart';
import 'package:bull_recoverbull/src/presentation/recoverbull_connection_projection.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_cubit.dart';
import 'package:bull_recoverbull/src/public/recoverbull_runtime.dart';
import 'package:bull_tor/tor.dart';
import 'package:bull_ui/bull_ui.dart' show BullConnectionPose;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:secrets/secrets.dart' as custody;
import 'package:secrets/testing.dart';

import 'support/inventory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FilePickerPlatform.instance = _Picker();

  test('cold start never authorizes Drive even with server consent', () async {
    FakeSecureStoragePlatform().install();
    final inventory = await VaultInventoryFixture.open();
    final owners = _Owners(consentAvailable: true)..granted = true;
    final routes = _Routes();
    addTearDown(routes.states.close);
    final drive = _DriveAuthorization();
    final runtime = await RecoverBullRuntime.openWithStorage(
      storage: recoverBullStorageForTesting(
        '${inventory.directory.path}/recoverbull.sqlite',
      ),
      driveDatasource: GoogleDriveAppDatasource(storage: drive),
      secrets: custody.Secrets(
        authority: inventory.authority,
        scratchDirectory: () async => inventory.directory.path,
      ),
      inventory: inventory.inventory,
      wallets: owners,
      environment: owners,
      permission: owners,
      routes: routes,
      clients: const TorHttpClientFactory(),
    );
    addTearDown(runtime.dispose);

    final coldStart = runtime.coldStart;
    if (coldStart == null) fail('Expected the runtime cold-start check');
    await coldStart.execute();

    expect(drive.requests, isEmpty);
    expect(routes.opens, 0, reason: 'no locally enrolled vaults');
  });

  group('vault route warmup', () {
    late RecoverBullRuntime runtime;
    late _Routes routes;
    late _Owners owners;
    late _ProbeClient client;

    setUp(() async {
      FakeSecureStoragePlatform().install();
      final inventory = await VaultInventoryFixture.open();
      final secrets = custody.Secrets(
        authority: inventory.authority,
        scratchDirectory: () async => inventory.directory.path,
      );
      routes = _Routes();
      owners = _Owners(consentAvailable: true);
      client = _ProbeClient();
      runtime = await RecoverBullRuntime.openWithStorage(
        storage: recoverBullStorageForTesting(
          '${inventory.directory.path}/recoverbull.sqlite',
        ),
        secrets: secrets,
        inventory: inventory.inventory,
        wallets: owners,
        environment: owners,
        permission: owners,
        routes: routes,
        clients: const TorHttpClientFactory(),
      );
      addTearDown(runtime.dispose);
      addTearDown(routes.states.close);
    });

    test(
      'opening the vault flow warms Tor without requesting the key server',
      () async {
        final flow = await runtime.flow(RecoverBullFlow.recoverVault);
        addTearDown(flow.close);
        expect(routes.warmups, 1);
        routes.warming.complete();
        await flow.cubit.settings();

        expect(flow.cubit.state.settings?.permissionGranted, isFalse);
        expect(routes.opens, 0);
      },
    );

    test(
      'warmup failure leaves the flow usable and its first probe succeeds',
      () async {
        await HttpOverrides.runZoned(() async {
          final flow = await runtime.flow(RecoverBullFlow.recoverVault);
          addTearDown(flow.close);
          await flow.cubit.settings();

          expect(routes.warmups, 1);
          expect(routes.warming.isCompleted, isFalse);
          expect(flow.cubit.state.settings?.permissionGranted, isFalse);

          final emitted = <VaultFlowState>[];
          final subscription = flow.cubit.stream.listen(emitted.add);
          addTearDown(subscription.cancel);
          const unavailable = TorUnavailable(
            source: TorSource.embedded,
            failure: TorBootstrapFailure(
              'fixture',
              TorDiagnostic.cantBootstrap,
            ),
          );
          routes.states.add(unavailable);
          routes.warming.completeError(const SocketException('fixture'));
          await pumpEventQueue();
          expect(flow.cubit.state.tor, same(unavailable));
          expect(flow.cubit.state.keyServer, KeyServerStatus.unknown);
          expect(flow.cubit.state.failure, isNull);
          expect(emitted.where((state) => state.failure != null), isEmpty);
          expect(routes.opens, 0);
          expect(client.requests, isEmpty);

          await flow.cubit.settings(AcceptBackupServer(owners.server));
          await flow.cubit.connect();
          await pumpEventQueue();
          expect(flow.cubit.state.keyServer, KeyServerStatus.online);
          expect(flow.cubit.state.failure, isNull);
          expect(routes.opens, 1);
          expect(client.requests, [owners.server.replace(path: '/info')]);

          VaultFlowState? previous;
          var evidence = noConnectionEvidence;
          final poses = <BullConnectionPose>[];
          for (final state in emitted) {
            evidence = observeRecoverBullConnection(evidence, previous, state);
            poses.add(
              projectRecoverBullConnection(
                state,
                evidence,
                diagnosticSettled: true,
                snowflakeAvailable: false,
              ).pose,
            );
            previous = state;
          }
          expect(poses, isNot(contains(BullConnectionPose.failed)));
          expect(
            poses,
            containsAllInOrder([
              BullConnectionPose.idle,
              BullConnectionPose.searching,
              BullConnectionPose.probing,
              BullConnectionPose.connected,
            ]),
          );
        }, createHttpClient: (_) => client);
      },
    );
  });

  test(
    'corrupt metadata blocks the server but preserves manual recovery',
    () async {
      final directory = await Directory.systemTemp.createTemp('rb-manual-');
      final file = File('${directory.path}/recoverbull.sqlite');
      await file.writeAsString('damaged local metadata');
      final original = await file.readAsBytes();
      final secure = FakeSecureStoragePlatform().install();
      final inventory = await VaultInventoryFixture.open();
      final secrets = custody.Secrets(
        authority: inventory.authority,
        scratchDirectory: () async => directory.path,
      );
      expect(
        await secrets.import(
          words: '${'abandon ' * 11}about'.split(' '),
          language: custody.Language.english,
        ),
        isA<Ok>(),
      );
      final context = VaultContext(
        fingerprint: Fingerprint('73c5da0a'),
        network: BitcoinNetwork.testnet,
      );
      await inventory.add(context.fingerprint);
      final backup = (await SecretsVaultRepository(
        secrets,
        inventory.inventory,
      ).create(context) as Ok<VaultBackup, RecoverBullFailure>).value;
      secure.entries.clear();
      final routes = _Routes();
      addTearDown(routes.states.close);
      final owners = _Owners();
      final runtime = await RecoverBullRuntime.openWithStorage(
        storage: recoverBullStorageForTesting(file.path),
        secrets: secrets,
        inventory: inventory.inventory,
        wallets: owners,
        environment: owners,
        permission: owners,
        routes: routes,
        clients: const TorHttpClientFactory(),
      );
      addTearDown(() async {
        await runtime.dispose();
        await directory.delete(recursive: true);
      });
      final flow = await runtime.flow(
        RecoverBullFlow.recoverVault,
        vault: backup.vault,
      );
      addTearDown(flow.close);
      await flow.cubit.settings();
      expect(flow.cubit.state.failure, isA<RecoverBullStorageDamagedFailure>());
      await flow.cubit.verify('test password', BitcoinNetwork.testnet);
      expect(flow.cubit.state.failure, isA<RecoverBullStorageDamagedFailure>());
      expect(routes.opens, 0);
      await flow.cubit.manual(backup.key, BitcoinNetwork.testnet);
      expect(flow.cubit.state.completion?.recovery, isA<VaultRecovered>());
      expect(
        flow.cubit.state.completion?.warning,
        isA<RecoverBullStorageDamagedFailure>(),
      );
      expect(await secrets.fetch(context.fingerprint), isA<Ok>());
      expect(owners.restored?.matches(context), isTrue);
      expect(routes.opens, 0);
      expect(await file.readAsBytes(), original);
    },
  );
}

final class _Routes implements WarmableRecoverBullRoutePort {
  int opens = 0;
  int warmups = 0;
  final warming = Completer<void>();
  final states = StreamController<TorConnectionState>.broadcast();

  @override
  Future<void> warmUp() {
    warmups++;
    return warming.future;
  }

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
  Stream<TorConnectionState> watch() => states.stream;

  @override
  bool get snowflakeAvailable => false;
}

final class _Owners
    implements
        RecoverBullWalletPort,
        RecoverBullEnvironmentPort,
        RecoverBullPermissionPort {
  final bool consentAvailable;
  final server = Uri.parse('http://fixture.onion');
  bool granted = false;
  VaultContext? restored;

  _Owners({this.consentAvailable = false});

  @override
  Future<Result<VaultContext?, RecoverBullFailure>> currentDefault() async =>
      const Ok(null);
  @override
  Future<Result<VaultContext, RecoverBullFailure>> restoreDefaults(
    VaultContext requested,
  ) async {
    restored = requested;
    return Ok(requested);
  }

  @override
  Future<Result<BitcoinNetwork, RecoverBullFailure>> currentNetwork() async =>
      const Ok(BitcoinNetwork.testnet);

  @override
  Stream<void> get networkChanges => const Stream.empty();

  @override
  Future<Result<RecoverBullEndpointConsent, RecoverBullFailure>>
  readPermission() async => consentAvailable
      ? Ok((
          server: server,
          network: BitcoinNetwork.testnet,
          granted: granted,
          revision: granted ? 1 : 0,
        ))
      : const Err(RecoverBullUnexpectedFailure());

  @override
  Future<Result<void, RecoverBullFailure>> savePermission(
    Uri server,
    bool allowed,
  ) async {
    if (!consentAvailable || server != this.server) {
      return const Err(RecoverBullUnexpectedFailure());
    }
    granted = allowed;
    return const Ok(null);
  }
}

final class _Picker extends FilePickerPlatform {}

final class _DriveAuthorization extends Fake implements BackupStorage {
  final requests = <bool>[];

  @override
  Future<Result<StorageSession, BackupStorageFailure>> authorize({
    required bool interactive,
    String scope = '',
  }) async {
    requests.add(interactive);
    return const Err(BackupStorageAuthorizationRequiredFailure());
  }
}

class _ProbeClient extends Mock implements HttpClient {
  final requests = <Uri>[];

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests.add(url);
    return _ProbeRequest();
  }
}

class _ProbeRequest extends Mock implements HttpClientRequest {
  @override
  final headers = _ProbeHeaders();

  @override
  Future<HttpClientResponse> close() async => _ProbeResponse();
}

class _ProbeHeaders extends Mock implements HttpHeaders {}

class _ProbeResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  _ProbeResponse()
    : super(
        Stream.value(
          utf8.encode(
            '{"canary":"🐦","secret_max_length":128,"rate_limit_cooldown":60,"rate_limit_max_attempts":3}',
          ),
        ),
      );

  @override
  int get statusCode => 200;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
