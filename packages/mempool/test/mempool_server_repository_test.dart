import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mempool/src/data/drift_mempool_server_repository.dart';
import 'package:mempool/src/data/mempool_dao.dart';
import 'package:mempool/src/data/mempool_database.dart';
import 'package:mempool/src/data/models/mempool_server_model.dart';
import 'package:mempool/src/data/tables/mempool_servers_table.drift.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:primitives/primitives.dart';

/// Serves a stored row whose network code the build cannot map to a reachable
/// network. A real query is always keyed by the requested persistence code, so
/// this is the only way to reach the repository's decode boundary with a value
/// the database could still hold after a downgrade.
class _StoredCodeDao extends MempoolDao {
  _StoredCodeDao(super.attachedDatabase, this.storedCode);

  final String storedCode;

  @override
  Future<MempoolServerRow?> fetchCustomServerByNetwork(Network network) async =>
      MempoolServerRow(
        url: 'custom.example',
        network: storedCode,
        isCustom: true,
        enableSsl: true,
      );

  @override
  Future<MempoolServerRow?> fetchDefaultServerByNetwork(
    Network network,
  ) async => MempoolServerRow(
    url: 'default.example',
    network: storedCode,
    isCustom: false,
    enableSsl: true,
  );
}

void main() {
  late MempoolDatabase database;

  setUp(() => database = MempoolDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  test(
    'an unknown stored code fails the load instead of choosing a network',
    () async {
      final repository = DriftMempoolServerRepository(
        mempoolServerStorageDatasource: _StoredCodeDao(
          database,
          'futureNetwork',
        ),
      );

      expect(
        await repository.fetchDefaultServer(BitcoinNetwork.mainnet),
        isA<Err<Object?, MempoolFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<MempoolLoadFailure>().having(
            (failure) => failure.serverKind,
            'server kind',
            MempoolServerKind.defaultServer,
          ),
        ),
      );
      expect(
        await repository.fetchCustomServer(BitcoinNetwork.mainnet),
        isA<Err<Object?, MempoolFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<MempoolLoadFailure>().having(
            (failure) => failure.serverKind,
            'server kind',
            MempoolServerKind.custom,
          ),
        ),
      );
    },
  );

  test('regtest uses the explorers of the build, never stored ones', () async {
    final repository = DriftMempoolServerRepository(
      mempoolServerStorageDatasource: MempoolDao(database),
    );

    for (final (network, url) in <(Network, String)>[
      (BitcoinNetwork.regtest, 'https://mempool.regtest.bull-wallet.com'),
      (LiquidNetwork.regtest, 'https://liquid-mempool.regtest.bull-wallet.com'),
    ]) {
      final server = (await repository.fetchDefaultServer(network))
          .fold((value) => value, (failure) => fail('$failure'));

      expect(server.fullUrl, url);
      expect(server.network, network);
      expect(server.isCustom, isFalse);
    }
    expect(await database.select(database.mempoolServers).get(), isEmpty);
  });

  for (final storedCode in [
    'bitcoinSignet',
    'bitcoinRegtest',
    'liquidRegtest',
  ]) {
    test('a stored $storedCode code never becomes a Mempool network', () async {
      final repository = DriftMempoolServerRepository(
        mempoolServerStorageDatasource: _StoredCodeDao(database, storedCode),
      );

      expect(
        await repository.fetchDefaultServer(BitcoinNetwork.mainnet),
        isA<Err<Object?, MempoolFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<MempoolLoadFailure>(),
        ),
      );
      expect(
        await repository.fetchCustomServer(BitcoinNetwork.mainnet),
        isA<Err<Object?, MempoolFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<MempoolLoadFailure>(),
        ),
      );
    });
  }

  test('a supported row round-trips its chain-qualified persistence code', () {
    final model = MempoolServerModel.fromSqlite(
      MempoolServerRow(
        url: 'mempool.space/testnet',
        network: BitcoinNetwork.testnet.persistenceCode,
        isCustom: false,
        enableSsl: true,
      ),
    );

    expect(model?.network, BitcoinNetwork.testnet);
    expect(model?.toSqlite().network, 'bitcoinTestnet');
    expect(model?.toEntity().network, BitcoinNetwork.testnet);
  });
}
