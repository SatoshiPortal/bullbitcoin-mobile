import 'package:drift/drift.dart';

import 'mempool_dao.dart';
import 'mempool_network_code.dart';
import 'tables/mempool_servers_table.drift.dart';
import 'tables/mempool_settings_table.drift.dart';

class MempoolSeeds {
  /// Persisted network of each default server URL, in seed order. Callers pass
  /// the four URLs positionally, so this list is the single place that order
  /// is defined.
  static const defaultNetworks = <MempoolNetworkCode>[
    MempoolNetworkCode.bitcoinMainnet,
    MempoolNetworkCode.bitcoinTestnet,
    MempoolNetworkCode.liquidMainnet,
    MempoolNetworkCode.liquidTestnet,
  ];

  /// The four default URLs, ordered like [defaultNetworks].
  static List<String> orderedUrls({
    required String bitcoinMainnet,
    required String bitcoinTestnet,
    required String liquidMainnet,
    required String liquidTestnet,
  }) => [bitcoinMainnet, bitcoinTestnet, liquidMainnet, liquidTestnet];

  static Future<void> seedDefaultServers(
    GeneratedDatabase database, {
    required String bitcoinMainnet,
    required String bitcoinTestnet,
    required String liquidMainnet,
    required String liquidTestnet,
  }) async {
    final dao = MempoolDao(database);
    final urls = orderedUrls(
      bitcoinMainnet: bitcoinMainnet,
      bitcoinTestnet: bitcoinTestnet,
      liquidMainnet: liquidMainnet,
      liquidTestnet: liquidTestnet,
    );
    for (var index = 0; index < defaultNetworks.length; index++) {
      await dao
          .into(dao.mempoolServers)
          .insertOnConflictUpdate(
            MempoolServerRow(
              url: urls[index],
              network: defaultNetworks[index].code,
              isCustom: false,
              enableSsl: true,
            ),
          );
    }
  }

  static Future<void> seedDefaultSettings(GeneratedDatabase database) async {
    final dao = MempoolDao(database);
    for (final network in defaultNetworks) {
      await dao
          .into(dao.mempoolSettings)
          .insertOnConflictUpdate(
            MempoolSettingsRow(
              network: network.code,
              useForFeeEstimation: true,
            ),
          );
    }
  }
}
