import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:bull_tor/tor.dart';
import 'package:mempool/mempool.dart';
import 'package:mempool/testing.dart';
import 'package:mempool/src/data/mempool_seeds.dart';
import 'package:mempool/src/data/tables/mempool_servers_table.dart';
import 'package:mempool/src/data/tables/mempool_servers_table.drift.dart';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'mempool_storage_failure_test.drift.dart';

@DriftDatabase(tables: [MempoolServers])
class TestDatabase extends $TestDatabase {
  TestDatabase(super.executor);

  @override
  int get schemaVersion => 1;
}

class _ServerReads extends QueryInterceptor {
  bool failCustom = false;
  bool failDefault = false;
  Object failure = Exception('Injected mempool storage read failure');
  int customReads = 0;
  int defaultReads = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (statement.contains('FROM "mempool_servers"') && args.length == 2) {
      final custom = args.last == true || args.last == 1;
      if (custom) {
        customReads++;
      } else {
        defaultReads++;
      }
      if (custom ? failCustom : failDefault) {
        throw failure;
      }
    }
    return executor.runSelect(statement, args);
  }
}

class _FakeDriftRemoteException implements DriftRemoteException {
  @override
  final Object remoteCause;

  @override
  final StackTrace? remoteStackTrace;

  _FakeDriftRemoteException(this.remoteCause, [this.remoteStackTrace]);

  @override
  String toString() => remoteCause.toString();
}

final _customLoadFailure = isA<Err<Uri, MempoolFailure>>().having(
  (result) => result.failure,
  'failure',
  isA<MempoolLoadFailure>().having(
    (failure) => failure.serverKind,
    'server kind',
    MempoolServerKind.custom,
  ),
);

void main() {
  late TestDatabase database;
  late _ServerReads reads;
  late Mempool mempool;

  setUp(() {
    reads = _ServerReads();
    database = TestDatabase(NativeDatabase.memory().interceptWith(reads));
    mempool = createMempoolForTesting(
      database: database,
      tor: () => throw StateError('Link lookup must not use Tor'),
      torHttp: const TorHttpClientFactory(),
    );
  });
  tearDown(() async => database.close());

  Future<void> insertServer(
    Network network,
    String url, {
    bool isCustom = false,
    bool enableSsl = true,
  }) async {
    final storedNetwork = network.persistenceCode;
    await database
        .into(database.mempoolServers)
        .insert(
          MempoolServersCompanion.insert(
            url: url,
            network: storedNetwork,
            isCustom: isCustom,
            enableSsl: Value(enableSsl),
          ),
        );
  }

  test('staging an onion prevents default lookup before probing it', () async {
    const network = BitcoinNetwork.mainnet;
    await insertServer(network, 'public.example.com');
    final selected = MempoolServer.tryCreateCustom(
      url: 'private.onion:8080',
      network: network,
      enableSsl: false,
    ).fold((server) => server, (_) => fail('Invalid test server'));
    expect(await mempool.servers.stageOnion(selected), isA<Ok>());
    final active = await mempool.servers.activeBase(network: network);
    expect(active.fold((value) => value.host, (_) => null), 'private.onion');
    expect(reads.defaultReads, 0);
    expect(await mempool.servers.trash(network: network), isA<Ok>());
    final defaultBase = await mempool.servers.activeBase(network: network);
    expect(
      defaultBase.fold((value) => value.host, (_) => null),
      'public.example.com',
    );
  });

  test(
    'a SQLite read failure keeps its parameters out of logs and failures',
    () async {
      final directory = await Directory.systemTemp.createTemp('mempool-log-');
      addTearDown(() async {
        await log.flush();
        log = Logger.replace(directory: Directory.current);
        await directory.delete(recursive: true);
      });
      log = Logger.replace(directory: directory);
      reads
        ..failCustom = true
        ..failure = SqliteException(
          extendedResultCode: 1555,
          message: 'constraint failed',
          causingStatement: 'SELECT * FROM mempool_servers WHERE url = ?',
          parametersToStatement: ['https://sentinel-host.example'],
        );

      final result = await mempool.links.transaction(
        'txid',
        network: BitcoinNetwork.mainnet,
      );

      expect(
        (result as Err<Uri, MempoolFailure>).failure.logMessage,
        'SqliteException code=19',
      );
      final lines = await log.readLogs();
      expect(
        lines.where((line) => line.contains('Failed to fetch custom mempool')),
        isNotEmpty,
      );
      for (final line in lines) {
        expect(line, isNot(contains('sentinel-host')));
      }
    },
  );

  test('a DriftRemoteException wrapping SqliteException logs its result code without parameters', () async {
    final directory = await Directory.systemTemp.createTemp('mempool-log-');
    addTearDown(() async {
      await log.flush();
      log = Logger.replace(directory: Directory.current);
      await directory.delete(recursive: true);
    });
    log = Logger.replace(directory: directory);
    reads
      ..failCustom = true
      ..failure = _FakeDriftRemoteException(
        SqliteException(
          extendedResultCode: 1555,
          message: 'constraint failed',
          causingStatement: 'SELECT * FROM mempool_servers WHERE url = ?',
          parametersToStatement: ['https://sentinel-host.example'],
        ),
        StackTrace.current,
      );

    final result = await mempool.links.transaction(
      'txid',
      network: BitcoinNetwork.mainnet,
    );

    expect(
      (result as Err<Uri, MempoolFailure>).failure.logMessage,
      'SqliteException code=19',
    );
    final lines = await log.readLogs();
    expect(
      lines.where(
        (line) =>
            line.contains('Failed to fetch custom mempool') &&
            line.contains('SqliteException code=19'),
      ),
      isNotEmpty,
    );
    for (final line in lines) {
      expect(line, isNot(contains('sentinel-host')));
    }
  });

  for (final network in MempoolSeeds.supportedNetworks) {
    group('$network storage resolution', () {
      setUp(() => insertServer(network, 'public.example.com/base'));

      test(
        'transaction lookup returns the storage failure as a value',
        () async {
          await insertServer(network, 'private.example.com', isCustom: true);
          reads.failCustom = true;
          final result = await mempool.links.transaction(
            'txid',
            network: network,
          );
          expect(result, _customLoadFailure);
          expect(reads.customReads, 1);
          expect(reads.defaultReads, 0);
        },
      );

      test('address lookup keeps the failure typed', () async {
        reads.failCustom = true;
        expect(
          await mempool.links.address('address', network: network),
          _customLoadFailure,
        );
        expect(reads.customReads, 1);
        expect(reads.defaultReads, 0);
      });

      test('configured custom server prevents default lookup', () async {
        await insertServer(
          network,
          'private.example.com:8080',
          isCustom: true,
          enableSsl: false,
        );
        final result = await mempool.links.address('address', network: network);
        expect(
          result,
          isA<Ok<Uri, MempoolFailure>>().having(
            (result) => result.value.toString(),
            'URL',
            'http://private.example.com:8080/address/address',
          ),
        );
        expect(reads.customReads, 1);
        expect(reads.defaultReads, 0);
      });

      test('successful no-row permits default lookup', () async {
        final result = await mempool.links.transaction(
          'txid',
          network: network,
        );
        expect(
          result,
          isA<Ok<Uri, MempoolFailure>>().having(
            (result) => result.value.toString(),
            'URL',
            'https://public.example.com/base/tx/txid',
          ),
        );
        expect(reads.customReads, 1);
        expect(reads.defaultReads, 1);
      });

      test('default read failure propagates after successful no-row', () async {
        reads.failDefault = true;
        final result = await mempool.links.transaction(
          'txid',
          network: network,
        );
        expect(
          result,
          isA<Err<Uri, MempoolFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<MempoolLoadFailure>().having(
              (failure) => failure.serverKind,
              'server kind',
              MempoolServerKind.defaultServer,
            ),
          ),
        );
        expect(reads.customReads, 1);
        expect(reads.defaultReads, 1);
      });

      test('fetch and trash select the persisted network', () async {
        await insertServer(network, 'private.example.com', isCustom: true);
        final selection = await mempool.servers.fetch(network: network);
        expect(
          selection,
          isA<Ok<MempoolServerSelection, MempoolFailure>>()
              .having(
                (result) => result.value.defaultServer.network,
                'network',
                network,
              )
              .having(
                (result) => result.value.customServer?.url,
                'custom URL',
                'private.example.com',
              ),
        );
        if (selection case Ok(:final value)) {
          final storeDefault = await mempool.servers.store(value.defaultServer);
          expect(
            storeDefault,
            isA<Err<void, MempoolFailure>>().having(
              (result) => result.failure,
              'failure',
              isA<MempoolServerSameAsDefaultFailure>(),
            ),
          );
        }
        expect(await mempool.servers.trash(network: network), isA<Ok>());
        expect(
          await mempool.servers.fetch(network: network),
          isA<Ok<MempoolServerSelection, MempoolFailure>>().having(
            (result) => result.value.customServer,
            'custom server',
            isNull,
          ),
        );
        expect(
          await mempool.servers.trash(network: network),
          isA<Err<void, MempoolFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<MempoolDeleteFailure>(),
          ),
        );
      });
    });
  }

  test('keeps the Bitcoin output fragment and seeded testnet path', () async {
    await insertServer(BitcoinNetwork.testnet, 'public.example.com/testnet');
    expect(
      await mempool.links.transaction(
        'txid',
        network: BitcoinNetwork.testnet,
        fragment: 'pj=1:rss:rs',
      ),
      isA<Ok<Uri, MempoolFailure>>().having(
        (result) => result.value.toString(),
        'URL',
        'https://public.example.com/testnet/tx/txid#pj=1:rss:rs',
      ),
    );
  });

  test('keeps the Liquid unblinded path and stored transport', () async {
    const host = 'private.example.com:8080';
    await insertServer(
      LiquidNetwork.testnet,
      host,
      isCustom: true,
      enableSsl: false,
    );
    expect(
      await mempool.links.unblindedTransaction(
        'tx/txid#blinded=details',
        network: LiquidNetwork.testnet,
      ),
      isA<Ok<Uri, MempoolFailure>>().having(
        (result) => result.value.toString(),
        'URL',
        'http://$host/tx/txid#blinded=details',
      ),
    );
  });

  test(
    'fees use the custom base then the default only after a successful miss',
    () async {
      const network = BitcoinNetwork.testnet;
      await insertServer(network, 'default.example.com/testnet');
      await insertServer(
        network,
        'private.example.com:8080',
        isCustom: true,
        enableSsl: false,
      );
      expect(
        await mempool.servers.activeBase(network: network),
        isA<Ok<Uri, MempoolFailure>>().having(
          (result) => result.value.toString(),
          'URL',
          'http://private.example.com:8080',
        ),
      );
      expect(reads.defaultReads, 0);
      reads.failCustom = true;
      expect(
        await mempool.servers.activeBase(network: network),
        _customLoadFailure,
      );
      expect(reads.defaultReads, 0);
      reads.failCustom = false;
      expect(await mempool.servers.trash(network: network), isA<Ok>());
      expect(
        await mempool.servers.activeBase(network: network),
        isA<Ok<Uri, MempoolFailure>>().having(
          (result) => result.value.toString(),
          'URL',
          'https://default.example.com/testnet',
        ),
      );
      expect(reads.defaultReads, 1);
    },
  );

  test('store validates and replaces only its network custom server', () async {
    const genesis =
        '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final paths = <String>[];
    server.listen((request) {
      final path = request.uri.path;
      paths.add(path);
      switch (path) {
        case '/api/v1/blocks/tip/height':
          request.response.write('880000');
        case '/api/block/$genesis':
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"id":"$genesis"}');
        default:
          request.response.statusCode = HttpStatus.notFound;
      }
      request.response.close();
    });
    const mainnet = BitcoinNetwork.mainnet;
    const testnet = BitcoinNetwork.testnet;
    await insertServer(mainnet, 'mainnet.example.com');
    await insertServer(mainnet, 'previous.example.com', isCustom: true);
    await insertServer(testnet, 'testnet.example.com');
    await insertServer(testnet, 'unchanged.example.com', isCustom: true);

    final url = '127.0.0.1:${server.port}';
    final custom = MempoolServer.tryCreateCustom(
      url: 'http://$url',
      network: BitcoinNetwork.mainnet,
      enableSsl: false,
    ).fold((value) => value, (_) => throw StateError('Invalid test server'));

    expect(await mempool.servers.store(custom), isA<Ok>());
    expect(paths, ['/api/v1/blocks/tip/height', '/api/block/$genesis']);

    final mainnetResult = await mempool.servers.fetch(
      network: BitcoinNetwork.mainnet,
    );
    expect(
      mainnetResult,
      isA<Ok<MempoolServerSelection, MempoolFailure>>().having(
        (result) => result.value.customServer,
        'custom server',
        custom,
      ),
    );
    final testnetResult = await mempool.servers.fetch(
      network: BitcoinNetwork.testnet,
    );
    expect(
      testnetResult,
      isA<Ok<MempoolServerSelection, MempoolFailure>>().having(
        (result) => result.value.customServer?.url,
        'custom URL',
        'unchanged.example.com',
      ),
    );
  });

  for (final (network, explorer) in <(Network, String)>[
    (BitcoinNetwork.regtest, 'https://mempool.regtest.bull-wallet.com'),
    (LiquidNetwork.regtest, 'https://liquid-mempool.regtest.bull-wallet.com'),
  ]) {
    test('$network has explorer links but no choice of server', () async {
      expect(
        await mempool.links.transaction('txid', network: network),
        isA<Ok<Uri, MempoolFailure>>().having(
          (result) => result.value,
          'link',
          Uri.parse('$explorer/tx/txid'),
        ),
      );
      final server = MempoolServer.existing(
        url: 'other.example.com',
        network: network,
        isCustom: true,
      );
      expect(await mempool.servers.fetch(network: network), isA<Err>());
      expect(await mempool.servers.store(server), isA<Err>());
      expect(await mempool.servers.trash(network: network), isA<Err>());
      expect(await mempool.servers.validate(server), isA<Err>());
      expect(
        MempoolServer.tryCreateCustom(
          url: 'other.example.com',
          network: network,
        ),
        isA<Err>(),
      );
    });
  }

  for (final network in <Network>[BitcoinNetwork.signet]) {
    test(
      '$network returns an unsupported failure before server lookup',
      () async {
        final link = await mempool.links.transaction('txid', network: network);
        expect(
          link,
          isA<Err<Uri, MempoolFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<MempoolUnsupportedNetworkFailure>().having(
              (failure) => failure.network,
              'network',
              network,
            ),
          ),
        );
        expect(await mempool.servers.fetch(network: network), isA<Err>());
        if (network is BitcoinNetwork) {
          expect(
            await mempool.servers.activeBase(network: network),
            isA<Err>(),
          );
        }
        final server = MempoolServer.existing(
          url: 'unsupported.example.com',
          network: network,
          isCustom: true,
        );
        expect(await mempool.servers.store(server), isA<Err>());
        expect(await mempool.servers.trash(network: network), isA<Err>());
        expect(await mempool.servers.validate(server), isA<Err>());
        expect(
          MempoolServer.tryCreateCustom(
            url: 'unsupported.example.com',
            network: network,
          ),
          isA<Err>(),
        );
        expect(reads.customReads, 0);
        expect(reads.defaultReads, 0);
      },
    );
  }

  group('default seeds', () {
    test(
      'associates each URL with its network whatever the map order',
      () async {
        await MempoolSeeds.seedDefaultServers(
          database,
          servers: {
            LiquidNetwork.testnet: 'shared.example',
            BitcoinNetwork.mainnet: 'shared.example',
            LiquidNetwork.mainnet: 'liquid.example',
            BitcoinNetwork.testnet: 'test.example',
          },
        );

        final rows = await database.select(database.mempoolServers).get();
        expect(rows.map((row) => (row.url, row.network)).toSet(), {
          ('shared.example', 'bitcoinMainnet'),
          ('shared.example', 'liquidTestnet'),
          ('liquid.example', 'liquidMainnet'),
          ('test.example', 'bitcoinTestnet'),
        });
      },
    );
  });
}
