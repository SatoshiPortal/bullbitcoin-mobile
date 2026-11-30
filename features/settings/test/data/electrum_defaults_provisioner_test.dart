import 'dart:async';
import 'dart:io';

import 'package:settings/testing.dart';
import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        DriftWrappedException,
        QueryInterceptor,
        QueryExecutor,
        QueryExecutorUser,
        TransactionExecutor;
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:drift/native.dart';
import 'package:electrum/electrum.dart';
import 'package:electrum/setup.dart';
import 'package:electrum/storage.dart'
    show ElectrumServerRow, ElectrumSettingsRow;
import 'package:electrum/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:legacy_storage/app_database_testing.dart' show DatabaseSeeds;
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

import '../../../../packages/electrum/test/electrum_test_database.dart';

class _AppSettings extends Mock implements Preferences {}

class _Status extends Mock implements ServerStatusPort {}

class _Tor extends Mock implements ElectrumTorSessionPort {}

final _fixtureProfile = RegtestElectrumProfile(host: '127.0.0.1');

Future<Result<void, ElectrumFailure>> _prepare(
  ElectrumDefaultsProvisioner provisioner,
  NetworkEnv environment, {
  RegtestElectrumProfile? regtestProfile,
}) => provisioner.prepareForegroundStorage(
  environment,
  regtestProfile: regtestProfile ?? _fixtureProfile,
);

/// These database tests explicitly select their local fixture, independently
/// of whether the application build offers a regtest runtime.
class _FixtureElectrumFacade extends ElectrumDefaultsProvisioner {
  _FixtureElectrumFacade(super.database);

  @override
  Future<Result<void, ElectrumFailure>> prepareForegroundStorage(
    NetworkEnv environment, {
    RegtestElectrumProfile? regtestProfile,
  }) => super.prepareForegroundStorage(
    environment,
    regtestProfile: regtestProfile ?? _fixtureProfile,
  );
}

ElectrumTestDatabase _openCatalog(QueryExecutor executor) =>
    ElectrumTestDatabase(
      executor,
      schemaVersion: SqliteDatabase.currentSchemaVersion,
    );

/// A typed SQLite refusal observed by [_EntryContentionInterceptor].
typedef _Refusal = ({int resultCode, String? causingStatement});

/// Test-only executor interceptor for transaction-entry contention.
///
/// It records the typed SQLite refusal each statement was reported with, and
/// calls [onBusy] as soon as a `SQLITE_BUSY` refusal happened, so a lock holder
/// can be released deterministically instead of on a timed delay.
final class _EntryContentionInterceptor extends QueryInterceptor {
  _EntryContentionInterceptor({this.onBusy});

  final void Function()? onBusy;

  /// Refusals raised while a transaction was running, with the statement that
  /// was refused, so the assertions see the typed values instead of a message.
  final transactionEntryRefusals = <_Refusal>[];

  /// Refusals this test injects while drift opens the parent connection. They
  /// are kept apart so no assertion can credit them to a transaction attempt.
  final parentOpenRefusals = <_Refusal>[];

  /// Parent connection opens requested since [armParentOpenFailure].
  var parentOpenAttempts = 0;

  var _armed = false;
  var _failParentOpenOnce = false;

  /// Arms a one-shot `SQLITE_BUSY` on the next parent connection open, which
  /// drift requests before it creates any transaction.
  void armParentOpenFailure() {
    _armed = true;
    _failParentOpenOnce = true;
    parentOpenAttempts = 0;
  }

  /// Drift opens the parent connection in `DatabaseConnectionUser.transaction`
  /// before it creates the transaction, and sends the transaction's
  /// `BEGIN IMMEDIATE` from [TransactionExecutor.ensureOpen], before it runs
  /// the callback. Both openings pass through here and must stay distinguished.
  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) {
    final inTransaction = executor is TransactionExecutor;
    if (!inTransaction && _armed) parentOpenAttempts++;
    if (!inTransaction && _failParentOpenOnce) {
      _failParentOpenOnce = false;
      final failure = SqliteException(
        extendedResultCode: 5,
        message: 'database is locked',
        causingStatement: 'PRAGMA foreign_keys = ON',
      );
      parentOpenRefusals.add(_describe(failure));
      return Future<bool>.error(failure);
    }
    return _observe(executor.ensureOpen(user), inTransaction: inTransaction);
  }

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _observe(
    executor.runCustom(statement, args),
    inTransaction: executor is TransactionExecutor,
  );

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _observe(
    executor.runDelete(statement, args),
    inTransaction: executor is TransactionExecutor,
  );

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _observe(
    executor.runInsert(statement, args),
    inTransaction: executor is TransactionExecutor,
  );

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _observe(
    executor.runUpdate(statement, args),
    inTransaction: executor is TransactionExecutor,
  );

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _observe(
    executor.runSelect(statement, args),
    inTransaction: executor is TransactionExecutor,
  );

  Future<T> _observe<T>(
    Future<T> operation, {
    required bool inTransaction,
  }) async {
    try {
      return await operation;
    } on Exception catch (error) {
      final failure = _sqliteException(error);
      if (failure != null && inTransaction) {
        transactionEntryRefusals.add(_describe(failure));
        if (failure.resultCode == 5) onBusy?.call();
      }
      rethrow;
    }
  }
}

_Refusal _describe(SqliteException failure) => (
  resultCode: failure.resultCode,
  causingStatement: failure.causingStatement,
);

SqliteException? _sqliteException(Object error) {
  Object? current = error;
  final seen = <Object>{};
  while (current != null && seen.add(current)) {
    switch (current) {
      case SqliteException():
        return current;
      case DriftRemoteException(:final remoteCause):
        current = remoteCause;
      case DriftWrappedException(:final cause):
        current = cause;
      case _:
        return null;
    }
  }
  return null;
}

Future<void> _withLegacyDatabase(
  File file,
  Future<void> Function(SqliteDatabase) use,
) async {
  final legacy = SqliteDatabase(NativeDatabase(file));
  try {
    await use(legacy);
  } finally {
    await legacy.close();
  }
}

Future<void> _initializeLegacyDatabase(File file) =>
    _withLegacyDatabase(file, (legacy) async {
      await legacy.customSelect('SELECT 1').getSingle();
    });

/// Opens [file] on two independent connections and holds a real write
/// transaction on the holder for the duration of [use]. The connection under
/// test runs in a background isolate and is intercepted by
/// [_EntryContentionInterceptor]; with [releaseOnContention] the holder commits
/// as soon as transaction entry was refused.
Future<void> _withHeldWriteTransaction(
  File file, {
  required bool releaseOnContention,
  required Future<void> Function(
    ElectrumTestDatabase database,
    _EntryContentionInterceptor interceptor,
  )
  use,
}) async {
  final release = Completer<void>();
  final interceptor = _EntryContentionInterceptor(
    onBusy: releaseOnContention
        ? () {
            if (!release.isCompleted) release.complete();
          }
        : null,
  );
  final holder = _openCatalog(NativeDatabase(file));
  final database = _openCatalog(
    NativeDatabase.createInBackground(file).interceptWith(interceptor),
  );
  final lockHeld = Completer<void>();
  try {
    // Model an interrupted or older unreleased foreground provisioning.
    await database.select(database.electrumSettings).get();
    await database.delete(database.electrumSettings).go();
    await database.delete(database.electrumServers).go();
    await holder.customStatement(
      'CREATE TABLE IF NOT EXISTS lock_holder (id INTEGER)',
    );
    final held = holder.transaction(() async {
      await holder.customInsert('INSERT INTO lock_holder (id) VALUES (1)');
      lockHeld.complete();
      await release.future;
    });
    await lockHeld.future;
    try {
      await use(database, interceptor);
    } finally {
      if (!release.isCompleted) release.complete();
      await held;
    }
  } finally {
    await database.close();
    await holder.close();
  }
}

void main() {
  late File legacyFile;
  late ElectrumTestDatabase database;
  late ElectrumDefaultsProvisioner provisioner;
  late DriftElectrumServerRepository servers;
  late DriftElectrumSettingsRepository settings;
  late _AppSettings app;
  late _Status status;
  late _Tor tor;

  setUpAll(() {
    registerFallbackValue(ElectrumServerNetwork.liquidRegtest);
    registerFallbackValue(Environment.mainnet);
  });

  setUp(() async {
    final directory = Directory.systemTemp.createTempSync('electrum-catalog-');
    addTearDown(() => directory.delete(recursive: true));
    legacyFile = File('${directory.path}/legacy.sqlite');
    await _initializeLegacyDatabase(legacyFile);
    database = _openCatalog(NativeDatabase(legacyFile));
    addTearDown(database.close);
    // Model an interrupted or older unreleased foreground provisioning.
    await database.select(database.electrumSettings).get();
    await database.delete(database.electrumSettings).go();
    await database.delete(database.electrumServers).go();
    provisioner = ElectrumDefaultsProvisioner(database);
    servers = DriftElectrumServerRepository(
      electrumServerStorageDatasource: ElectrumServerStorageDatasource(
        sqlite: database,
        regtestProfile: _fixtureProfile,
      ),
    );
    settings = DriftElectrumSettingsRepository(
      electrumSettingsStorageDatasource: ElectrumSettingsStorageDatasource(
        sqlite: database,
      ),
    );
    app = _AppSettings();
    when(() => app.fetch()).thenAnswer(
      (_) async => Ok(
        const SettingsEntity(
          environment: Environment.regtest,
          isSuperuser: true,
          isDevModeEnabled: true,
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
        ),
      ),
    );
    status = _Status();
    when(
      () => status.checkElectrum(
        url: any(named: 'url'),
        network: any(named: 'network'),
        validateDomain: any(named: 'validateDomain'),
        timeout: any(named: 'timeout'),
        retry: any(named: 'retry'),
        proxyEndpoint: any(named: 'proxyEndpoint'),
      ),
    ).thenAnswer((_) async => ElectrumServerStatus.online);
    tor = _Tor();
    when(
      () => tor.open(
        network: any(named: 'network'),
        serverUrl: any(named: 'serverUrl'),
        isCustom: any(named: 'isCustom'),
        externalProxyEnabled: any(named: 'externalProxyEnabled'),
        externalProxyPort: any(named: 'externalProxyPort'),
      ),
    ).thenAnswer((_) async => null);
  });

  Future<Result<ElectrumPreferences, Failure>> readPreferences() async =>
      (await app.fetch()).map(
        (settings) => (
          isSuperuser: settings.isSuperuser,
          isDevModeEnabled: settings.isDevModeEnabled,
          useTorProxy: settings.useTorProxy,
          torProxyPort: settings.torProxyPort,
        ),
      );

  ElectrumServersAdapter adapter() => ElectrumServersAdapter(
    serverRepository: servers,
    settingsRepository: settings,
    readPreferences: readPreferences,
    torSessionPort: tor,
  );
  LoadElectrumServerDataUsecase loader() => LoadElectrumServerDataUsecase(
    electrumServerRepository: servers,
    electrumSettingsRepository: settings,
    serverStatusPort: status,
    torSessionPort: tor,
    readPreferences: readPreferences,
  );

  Future<Result<ElectrumServerChecks, ElectrumFailure>> loadNetwork(
    ElectrumServerNetwork network,
  ) => loader().execute(network: network);

  SetActiveNetworkUsecase selector() => SetActiveNetworkUsecase(
    settingsRepository: app,
    electrumSettings: _FixtureElectrumFacade(database),
  );

  Future<void> seedProductionCatalogs() async {
    await _withLegacyDatabase(legacyFile, (legacy) async {
      await DatabaseSeeds.seedDefaultElectrumServers(legacy);
      await DatabaseSeeds.seedDefaultElectrumSettings(legacy);
    });
    for (final network in [
      ElectrumServerNetwork.bitcoinRegtest,
      ElectrumServerNetwork.liquidRegtest,
    ]) {
      await database.managers.electrumSettings
          .filter((f) => f.network(network))
          .delete();
      await database.managers.electrumServers
          .filter((f) => f.network.equals(network.storageName))
          .delete();
    }
  }

  test(
    'foreground provisioning completes before the first parallel readers',
    () async {
      final prepared = await _prepare(provisioner, NetworkEnv.regtest);
      final (connection, response) = await (
        adapter().runWithFallback(
          network: ElectrumServerNetwork.liquidRegtest,
          operation: (connection) async => connection,
        ),
        loader().execute(network: ElectrumServerNetwork.liquidRegtest),
      ).wait;
      expect(prepared, isA<Ok>());
      expect(connection.url, 'tcp://127.0.0.1:50001');
      expect(connection.validateDomain, isTrue);
      response.fold((value) {
        expect(
          value.servers.single.network,
          ElectrumServerNetwork.liquidRegtest,
        );
        expect(value.settings.network, ElectrumServerNetwork.liquidRegtest);
      }, (failure) => fail('Unexpected ${failure.runtimeType}'));
    },
  );

  test('unprepared readers fail closed without writes or probes', () async {
    expect(
      await loader().execute(network: ElectrumServerNetwork.liquidRegtest),
      isA<Err>(),
    );
    await expectLater(
      adapter().runWithFallback(
        network: ElectrumServerNetwork.liquidRegtest,
        operation: (_) async => fail('Unexpected transport'),
      ),
      throwsException,
    );
    expect(await database.select(database.electrumSettings).get(), isEmpty);
    expect(await database.select(database.electrumServers).get(), isEmpty);
    verifyZeroInteractions(status);
    verifyZeroInteractions(tor);
  });

  test('repeat/concurrent preparation preserves custom endpoints, priorities and options', () async {
    const network = ElectrumServerNetwork.liquidRegtest;
    await database
        .into(database.electrumSettings)
        .insert(
          ElectrumSettingsRow(
            network: network,
            validateDomain: false,
            stopGap: 111,
            timeout: 42,
            retry: 7,
            socks5: '127.0.0.1:19050',
          ),
        );
    // A user may have chosen even the canonical endpoint as a custom server.
    await database
        .into(database.electrumServers)
        .insert(
          const ElectrumServerRow(
            url: 'tcp://127.0.0.1:50001',
            network: 'liquidRegtest',
            priority: 12,
            isCustom: true,
          ),
        );
    await database
        .into(database.electrumServers)
        .insert(
          const ElectrumServerRow(
            url: 'ssl://custom.example:50002',
            network: 'liquidRegtest',
            priority: 4,
            isCustom: true,
          ),
        );
    await Future.wait(
      List.generate(4, (_) => _prepare(provisioner, NetworkEnv.regtest)),
    );
    await _prepare(provisioner, NetworkEnv.regtest);
    final row = await database.managers.electrumSettings
        .filter((f) => f.network(network))
        .getSingle();
    expect(
      (row.validateDomain, row.stopGap, row.timeout, row.retry, row.socks5),
      (false, 111, 42, 7, '127.0.0.1:19050'),
    );
    final result = await servers.fetchActiveServers(network: network);
    result.fold((values) {
      expect(values.map((value) => value.priority), [4, 12]);
      expect(values.every((value) => value.isCustom), isTrue);
    }, (failure) => fail('Unexpected ${failure.runtimeType}'));
  });

  test('read-only background never repairs missing rows', () async {
    final readonly = ElectrumDefaultsProvisioner(database, readOnly: true);
    expect(await loadNetwork(ElectrumServerNetwork.liquidRegtest), isA<Err>());
    expect(await _prepare(readonly, NetworkEnv.regtest), isA<Err>());
    expect(await database.select(database.electrumSettings).get(), isEmpty);
    expect(await database.select(database.electrumServers).get(), isEmpty);
    await _prepare(provisioner, NetworkEnv.regtest);
    expect(await loadNetwork(ElectrumServerNetwork.liquidRegtest), isA<Ok>());
    await database.delete(database.electrumServers).go();
    expect(await loadNetwork(ElectrumServerNetwork.bitcoinRegtest), isA<Err>());
    expect(await database.select(database.electrumServers).get(), isEmpty);
  });

  test(
    'an interrupted server insert rolls back settings and can be retried',
    () async {
      await database.customStatement(
        "CREATE TRIGGER interrupt_liquid BEFORE INSERT ON electrum_servers WHEN NEW.network = 'liquidRegtest' BEGIN SELECT RAISE(ABORT, 'simulated interruption'); END",
      );
      expect(await _prepare(provisioner, NetworkEnv.regtest), isA<Err>());
      expect(await database.select(database.electrumSettings).get(), isEmpty);
      expect(await database.select(database.electrumServers).get(), isEmpty);
      expect(
        await loadNetwork(ElectrumServerNetwork.liquidRegtest),
        isA<Err>(),
      );
      await database.customStatement('DROP TRIGGER interrupt_liquid');
      expect(await _prepare(provisioner, NetworkEnv.regtest), isA<Ok>());
      expect(await loadNetwork(ElectrumServerNetwork.liquidRegtest), isA<Ok>());
    },
  );

  test('two foreground connections preserve one canonical set', () async {
    final directory = Directory.systemTemp.createTempSync(
      'electrum-provision-',
    );
    final file = File('${directory.path}/test.sqlite');
    await _initializeLegacyDatabase(file);
    final first = _openCatalog(
      NativeDatabase.createInBackground(
        file,
        setup: (db) => db.execute('PRAGMA busy_timeout = 2000'),
      ),
    );
    ElectrumTestDatabase? second;
    try {
      await first.select(first.electrumSettings).get();
      await first.delete(first.electrumSettings).go();
      await first.delete(first.electrumServers).go();
      final other = second = _openCatalog(
        NativeDatabase.createInBackground(
          file,
          setup: (db) => db.execute('PRAGMA busy_timeout = 2000'),
        ),
      );
      final results = await Future.wait([
        _prepare(ElectrumDefaultsProvisioner(first), NetworkEnv.regtest),
        _prepare(ElectrumDefaultsProvisioner(other), NetworkEnv.regtest),
      ]);
      expect(results, everyElement(isA<Ok>()));
      expect(await first.select(first.electrumSettings).get(), hasLength(2));
      expect(await other.select(other.electrumServers).get(), hasLength(2));
    } finally {
      await second?.close();
      await first.close();
      directory.deleteSync(recursive: true);
    }
  });

  test(
    'a parent connection open failure is not retried as entry contention',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'electrum-provision-parent-open-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/test.sqlite');
      await _initializeLegacyDatabase(file);
      final interceptor = _EntryContentionInterceptor();
      final database = _openCatalog(
        NativeDatabase.createInBackground(file).interceptWith(interceptor),
      );
      addTearDown(database.close);
      // Model an interrupted or older unreleased foreground provisioning.
      await database.select(database.electrumSettings).get();
      await database.delete(database.electrumSettings).go();
      await database.delete(database.electrumServers).go();
      interceptor.armParentOpenFailure();
      final result = await _prepare(
        ElectrumDefaultsProvisioner(database),
        NetworkEnv.regtest,
      );
      // Drift opens the parent connection before it creates the transaction,
      // so this refused open must fail once instead of being retried.
      expect(interceptor.parentOpenAttempts, 1);
      expect(interceptor.parentOpenRefusals, hasLength(1));
      expect(interceptor.transactionEntryRefusals, isEmpty);
      expect(switch (result) {
        Err(:final failure) => failure,
        Ok() => null,
      }, isA<ElectrumSaveFailure>());
      expect(await database.select(database.electrumSettings).get(), isEmpty);
      expect(await database.select(database.electrumServers).get(), isEmpty);
    },
  );

  test(
    'transaction entry contention is retried until the holder commits',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'electrum-provision-contention-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/test.sqlite');
      await _initializeLegacyDatabase(file);
      await _withHeldWriteTransaction(
        file,
        releaseOnContention: true,
        use: (database, interceptor) async {
          final result = await _prepare(
            ElectrumDefaultsProvisioner(database),
            NetworkEnv.regtest,
          );
          expect(interceptor.parentOpenRefusals, isEmpty);
          expect(interceptor.transactionEntryRefusals, isNotEmpty);
          expect(
            interceptor.transactionEntryRefusals.map(
              (refusal) => refusal.resultCode,
            ),
            everyElement(5),
          );
          expect(
            interceptor.transactionEntryRefusals.map(
              (refusal) => refusal.causingStatement,
            ),
            everyElement('BEGIN IMMEDIATE'),
          );
          expect(result, isA<Ok>());
          final settings = await database
              .select(database.electrumSettings)
              .get();
          expect(
            settings.map((row) => row.network),
            unorderedEquals([
              ElectrumServerNetwork.bitcoinRegtest,
              ElectrumServerNetwork.liquidRegtest,
            ]),
          );
          final servers = await database.select(database.electrumServers).get();
          expect(
            servers.map((row) => row.url),
            unorderedEquals([
              _fixtureProfile.endpoint(isLiquid: false),
              _fixtureProfile.endpoint(isLiquid: true),
            ]),
          );
          expect(servers, hasLength(2));
        },
      );
    },
  );

  test('contention held through every attempt fails without writing', () async {
    final directory = Directory.systemTemp.createTempSync(
      'electrum-provision-exhaustion-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/test.sqlite');
    await _initializeLegacyDatabase(file);
    await _withHeldWriteTransaction(
      file,
      releaseOnContention: false,
      use: (database, interceptor) async {
        final result = await _prepare(
          ElectrumDefaultsProvisioner(database),
          NetworkEnv.regtest,
        );
        expect(switch (result) {
          Err(:final failure) => failure,
          Ok() => null,
        }, isA<ElectrumSaveFailure>());
        // One immediate attempt and four retries, each refused at entry.
        expect(interceptor.parentOpenRefusals, isEmpty);
        expect(interceptor.transactionEntryRefusals, hasLength(5));
        expect(
          interceptor.transactionEntryRefusals.map(
            (refusal) => refusal.resultCode,
          ),
          everyElement(5),
        );
        expect(
          interceptor.transactionEntryRefusals.map(
            (refusal) => refusal.causingStatement,
          ),
          everyElement('BEGIN IMMEDIATE'),
        );
        expect(await database.select(database.electrumSettings).get(), isEmpty);
        expect(await database.select(database.electrumServers).get(), isEmpty);
      },
    );
  });

  test('configured host replaces only managed defaults, preserving priority and custom URLs', () async {
    await _prepare(provisioner, NetworkEnv.regtest);
    await database.customStatement(
      "UPDATE electrum_servers SET priority = 9 WHERE is_custom = 0",
    );
    await database
        .into(database.electrumServers)
        .insert(
          const ElectrumServerRow(
            url: 'tcp://custom.example:60001',
            network: 'liquidRegtest',
            priority: 3,
            isCustom: true,
          ),
        );
    final facade = _FixtureElectrumFacade(database);
    expect(
      await facade.prepareForegroundStorage(
        NetworkEnv.regtest,
        regtestProfile: RegtestElectrumProfile(host: 'stack.example'),
      ),
      isA<Ok>(),
    );
    final defaults = await database.managers.electrumServers
        .filter((f) => f.isCustom(false))
        .get();
    expect(
      defaults.map((row) => row.url),
      unorderedEquals([
        'tcp://stack.example:50000',
        'tcp://stack.example:50001',
      ]),
    );
    expect(defaults.every((row) => row.priority == 9), isTrue);
    final active = await servers.fetchActiveServers(
      network: ElectrumServerNetwork.liquidRegtest,
    );
    active.fold(
      (values) => expect(values.single.url, 'tcp://custom.example:60001'),
      (failure) => fail('Unexpected ${failure.runtimeType}'),
    );
    expect(await loadNetwork(ElectrumServerNetwork.liquidRegtest), isA<Ok>());
    // A fresh read-only reader uses persisted endpoints without a process-local gate.
    expect(await loadNetwork(ElectrumServerNetwork.liquidRegtest), isA<Ok>());
  });

  for (final boot in [NetworkEnv.mainnet, NetworkEnv.testnet]) {
    test(
      '$boot preparation preserves both production networks for hot switching',
      () async {
        const productionNetworks = [
          ElectrumServerNetwork.bitcoinMainnet,
          ElectrumServerNetwork.liquidMainnet,
          ElectrumServerNetwork.bitcoinTestnet,
          ElectrumServerNetwork.liquidTestnet,
        ];
        for (final network in productionNetworks) {
          await database
              .into(database.electrumSettings)
              .insert(
                ElectrumSettingsRow(
                  network: network,
                  validateDomain: true,
                  stopGap: 20,
                  timeout: 5,
                  retry: 5,
                ),
              );
          await database
              .into(database.electrumServers)
              .insert(
                ElectrumServerRow(
                  url: 'ssl://${network.storageName}.example:50002',
                  network: network.storageName,
                  priority: 0,
                  isCustom: false,
                ),
              );
        }
        expect(await _prepare(provisioner, boot), isA<Ok>());
        for (final network in productionNetworks) {
          expect(await loadNetwork(network), isA<Ok>());
        }
        expect(
          await database.select(database.electrumSettings).get(),
          hasLength(4),
        );
        expect(
          await database.select(database.electrumServers).get(),
          hasLength(4),
        );
      },
    );
  }

  for (final production in [NetworkEnv.mainnet, NetworkEnv.testnet]) {
    test('$production preparation does not create fixture data', () async {
      expect(await _prepare(provisioner, production), isA<Ok>());
      expect(await database.select(database.electrumSettings).get(), isEmpty);
      expect(await database.select(database.electrumServers).get(), isEmpty);
    });
  }
  test(
    'hot selector production boot to regtest provisions before activation',
    () async {
      await seedProductionCatalogs();
      expect(await _prepare(provisioner, NetworkEnv.mainnet), isA<Ok>());
      var selected = Environment.mainnet;
      var callbacks = 0;
      var catalogPresentAtActivation = false;
      when(() => app.fetch()).thenAnswer(
        (_) async => Ok(
          SettingsEntity(
            environment: selected,
            isSuperuser: true,
            isDevModeEnabled: true,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'USD',
          ),
        ),
      );
      when(() => app.setEnvironment(any())).thenAnswer((invocation) async {
        callbacks++;
        final rows = await servers.fetchAll(
          network: ElectrumServerNetwork.liquidRegtest,
        );
        catalogPresentAtActivation = rows.fold(
          (value) => value.isNotEmpty,
          (_) => false,
        );
        selected = invocation.positionalArguments.single as Environment;
        return const Ok(null);
      });
      expect(await selector().execute(NetworkEnv.regtest), isA<Ok>());
      expect(catalogPresentAtActivation, isTrue);
      expect(selected, Environment.regtest);
      expect(callbacks, 1);
      expect(
        await loadNetwork(ElectrumServerNetwork.bitcoinRegtest),
        isA<Ok>(),
      );
      expect(await loadNetwork(ElectrumServerNetwork.liquidRegtest), isA<Ok>());
    },
  );

  test(
    'Electrum reads and updates existing v16 custom order and options',
    () async {
      const network = ElectrumServerNetwork.bitcoinMainnet;
      const first = 'tcp://first.example:50001';
      const second = 'ssl://second.example:50002';
      const defaultUrl = 'ssl://default.example:50002';
      await _withLegacyDatabase(
        legacyFile,
        DatabaseSeeds.seedDefaultElectrumSettings,
      );
      for (final (url, priority, isCustom) in [
        (first, 7, true),
        (second, 9, true),
        (defaultUrl, 0, false),
      ]) {
        await database
            .into(database.electrumServers)
            .insert(
              ElectrumServerRow(
                url: url,
                network: network.storageName,
                priority: priority,
                isCustom: isCustom,
              ),
            );
      }
      final electrum = createElectrumForTesting(
        database: database,
        readPreferences: readPreferences,
        tor: () => throw StateError('Catalog reads must not open Tor'),
      );

      final original = await electrum.servers.fetch(network: network);
      expect(
        original.fold(
          (servers) => servers
              .where((server) => server.isCustom)
              .map((server) => server.url),
          (_) => null,
        ),
        [first, second],
      );
      final reordered = await electrum.servers.prioritize([
        second,
        first,
      ], network: network);
      expect(
        reordered.fold(
          (servers) => servers.map((server) => (server.url, server.priority)),
          (_) => null,
        ),
        [(second, 0), (first, 1)],
      );
      final staleOrder = await electrum.servers.prioritize([
        first,
        defaultUrl,
      ], network: network);
      expect(
        staleOrder,
        isA<Err<List<ElectrumEndpoint>, ElectrumFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<ElectrumInvalidOrderFailure>(),
        ),
      );
      final persisted = await electrum.servers.fetch(network: network);
      expect(
        persisted.fold(
          (servers) => servers
              .where((server) => server.isCustom)
              .map((server) => server.url),
          (_) => null,
        ),
        [second, first],
      );

      final stored = await electrum.servers.options.store(
        const ElectrumOptions(
          stopGap: 45,
          timeout: 17,
          retry: 2,
          validateDomain: false,
          network: network,
          socks5: '',
        ),
      );
      expect(stored, isA<Ok>());
      final options = await electrum.servers.options.fetch(network: network);
      expect(
        options.fold(
          (options) => (
            options.stopGap,
            options.timeout,
            options.retry,
            options.validateDomain,
            options.socks5,
          ),
          (_) => null,
        ),
        (45, 17, 2, false, ''),
      );
    },
  );

  for (final target in [Environment.mainnet, Environment.testnet]) {
    test(
      'hot selector regtest boot to $target leaves production readers usable',
      () async {
        await seedProductionCatalogs();
        expect(await _prepare(provisioner, NetworkEnv.regtest), isA<Ok>());
        var selected = Environment.regtest;
        when(() => app.fetch()).thenAnswer(
          (_) async => Ok(
            SettingsEntity(
              environment: selected,
              isSuperuser: true,
              isDevModeEnabled: true,
              bitcoinUnit: BitcoinUnit.sats,
              currencyCode: 'USD',
            ),
          ),
        );
        when(() => app.setEnvironment(any())).thenAnswer((invocation) async {
          selected = invocation.positionalArguments.single as Environment;
          return const Ok(null);
        });
        expect(await selector().execute(target.networkEnv), isA<Ok>());
        expect(selected, target);
        for (final liquid in [false, true]) {
          final network = ElectrumServerNetwork.fromNetworkEnv(
            target.networkEnv,
            isLiquid: liquid,
          );
          expect(await loadNetwork(network), isA<Ok>());
          final connection = await adapter().runWithFallback(
            network: network,
            operation: (connection) async => connection,
          );
          expect(connection.url, isNotEmpty);
        }
      },
    );
  }

  test('hot selector provisioning failure rolls back both tables and never activates', () async {
    var selected = Environment.mainnet;
    var callbacks = 0;
    when(() => app.fetch()).thenAnswer(
      (_) async => Ok(
        SettingsEntity(
          environment: selected,
          isSuperuser: true,
          isDevModeEnabled: true,
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
        ),
      ),
    );
    when(() => app.setEnvironment(any())).thenAnswer((invocation) async {
      callbacks++;
      selected = invocation.positionalArguments.single as Environment;
      return const Ok(null);
    });
    await database.customStatement(
      "CREATE TRIGGER fail_select_regtest BEFORE INSERT ON electrum_servers WHEN NEW.network = 'liquidRegtest' BEGIN SELECT RAISE(ABORT, 'fixture provisioning failure'); END",
    );
    expect(await selector().execute(NetworkEnv.regtest), isA<Err>());
    expect(selected, Environment.mainnet);
    expect(callbacks, 0);
    expect(await database.select(database.electrumServers).get(), isEmpty);
    expect(await database.select(database.electrumSettings).get(), isEmpty);
  });

  test('colliding custom default survives provisioning then delete restores and reloads it', () async {
    final profile = RegtestElectrumProfile(host: 'stack.example');
    final datasource = ElectrumServerStorageDatasource(
      sqlite: database,
      regtestProfile: profile,
    );
    servers = DriftElectrumServerRepository(
      electrumServerStorageDatasource: datasource,
    );
    expect(
      await _prepare(provisioner, NetworkEnv.regtest, regtestProfile: profile),
      isA<Ok>(),
    );
    final url = profile.endpoint(isLiquid: true);
    await datasource.store(
      ElectrumServerModel(
        url: url,
        network: ElectrumServerNetwork.liquidRegtest,
        priority: 12,
        isCustom: true,
      ),
    );
    await _prepare(provisioner, NetworkEnv.regtest, regtestProfile: profile);
    final preserved = await datasource.fetchByUrl(
      url,
      network: ElectrumServerNetwork.liquidRegtest,
    );
    expect(preserved?.isCustom, isTrue);
    expect(preserved?.priority, 12);
    expect(
      await servers.delete(
        url: url,
        network: ElectrumServerNetwork.liquidRegtest,
      ),
      isA<Ok>(),
    );
    final restored = await datasource.fetchByUrl(
      url,
      network: ElectrumServerNetwork.liquidRegtest,
    );
    expect(restored?.isCustom, isFalse);
    expect(restored?.priority, 0);
    expect(await loadNetwork(ElectrumServerNetwork.liquidRegtest), isA<Ok>());
  });

  test(
    'colliding custom restore failure rolls back the deletion transaction',
    () async {
      await _prepare(provisioner, NetworkEnv.regtest);
      const url = 'tcp://127.0.0.1:50001';
      final datasource = ElectrumServerStorageDatasource(
        sqlite: database,
        regtestProfile: _fixtureProfile,
      );
      await datasource.store(
        ElectrumServerModel(
          url: url,
          network: ElectrumServerNetwork.liquidRegtest,
          priority: 9,
          isCustom: true,
        ),
      );
      await database.customStatement(
        "CREATE TRIGGER fail_default_restore BEFORE INSERT ON electrum_servers WHEN NEW.network = 'liquidRegtest' AND NEW.is_custom = 0 BEGIN SELECT RAISE(ABORT, 'fixture restore failure'); END",
      );
      expect(
        await servers.delete(
          url: url,
          network: ElectrumServerNetwork.liquidRegtest,
        ),
        isA<Err>(),
      );
      final retained = await datasource.fetchByUrl(
        url,
        network: ElectrumServerNetwork.liquidRegtest,
      );
      expect(retained?.isCustom, isTrue);
      expect(retained?.priority, 9);
    },
  );
  test('Liquid readers do not depend on the sibling Bitcoin catalog', () async {
    await _prepare(provisioner, NetworkEnv.regtest);
    await database.managers.electrumSettings
        .filter((f) => f.network(ElectrumServerNetwork.bitcoinRegtest))
        .delete();
    await database.managers.electrumServers
        .filter((f) => f.network.equals('bitcoinRegtest'))
        .delete();
    expect(await loadNetwork(ElectrumServerNetwork.liquidRegtest), isA<Ok>());
    final connection = await adapter().runWithFallback(
      network: ElectrumServerNetwork.liquidRegtest,
      operation: (connection) async => connection,
    );
    expect(connection.url, 'tcp://127.0.0.1:50001');
  });
}
