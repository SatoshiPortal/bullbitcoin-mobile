import 'package:drift/drift.dart';
import 'package:primitives/primitives.dart';

import 'mempool_dao.dart';
import 'tables/mempool_servers_table.drift.dart';
import 'tables/mempool_settings_table.drift.dart';

class MempoolSeeds {
  /// The networks Mempool can reach with a public explorer. Seeds, settings and
  /// import all cover exactly these four.
  static const supportedNetworks = <Network>[
    BitcoinNetwork.mainnet,
    BitcoinNetwork.testnet,
    LiquidNetwork.mainnet,
    LiquidNetwork.testnet,
  ];

  /// Seeds the four default servers, one per supported network.
  ///
  /// [servers] maps each network to its URL, so a URL can never drift onto
  /// another network through positional ordering.
  static Future<void> seedDefaultServers(
    GeneratedDatabase database, {
    required Map<Network, String> servers,
  }) async {
    final dao = MempoolDao(database);
    for (final entry in servers.entries) {
      await dao
          .into(dao.mempoolServers)
          .insertOnConflictUpdate(
            MempoolServerRow(
              url: entry.value,
              network: entry.key.persistenceCode,
              isCustom: false,
              enableSsl: true,
            ),
          );
    }
  }

  static Future<void> seedDefaultSettings(GeneratedDatabase database) async {
    final dao = MempoolDao(database);
    for (final network in supportedNetworks) {
      await dao
          .into(dao.mempoolSettings)
          .insertOnConflictUpdate(
            MempoolSettingsRow(
              network: network.persistenceCode,
              useForFeeEstimation: true,
            ),
          );
    }
  }
}
