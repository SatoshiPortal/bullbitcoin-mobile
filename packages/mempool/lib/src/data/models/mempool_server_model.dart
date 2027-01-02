import 'package:mempool/src/data/tables/mempool_servers_table.drift.dart';
import 'package:mempool/src/domain/entities/mempool_server.dart';
import 'package:primitives/primitives.dart';

/// Pure persistence mirror of a `mempool_servers` row.
///
/// [network] is decoded from its chain-qualified
/// [NetworkPersistenceCode.persistenceCode] once, in [fromSqlite], and encoded
/// in [toSqlite]. A stored code this build does not know — or one for a
/// network Mempool has no public explorer for — never becomes a network: the
/// decode returns `null` and the repository reports a typed load failure.
class MempoolServerModel {
  final String url;
  final Network network;
  final bool isCustom;
  final bool enableSsl;

  MempoolServerModel({
    required this.url,
    required this.network,
    required this.isCustom,
    this.enableSsl = true,
  });

  /// Decodes a row, or `null` when its stored code is not a network this
  /// build can reach.
  static MempoolServerModel? fromSqlite(MempoolServerRow row) {
    final network = tryNetworkFromPersistenceCode(row.network);
    if (network == null ||
        !NetworkCapabilities.supports(
          network,
          NetworkCapability.publicFeeEstimates,
        )) {
      return null;
    }
    return MempoolServerModel(
      url: row.url,
      network: network,
      isCustom: row.isCustom,
      enableSsl: row.enableSsl,
    );
  }

  static MempoolServerModel fromEntity(MempoolServer entity) {
    return MempoolServerModel(
      url: entity.url,
      network: entity.network,
      isCustom: entity.isCustom,
      enableSsl: entity.enableSsl,
    );
  }

  MempoolServerRow toSqlite() {
    return MempoolServerRow(
      url: url,
      network: network.persistenceCode,
      isCustom: isCustom,
      enableSsl: enableSsl,
    );
  }

  MempoolServer toEntity() {
    return MempoolServer.existing(
      url: url,
      network: network,
      isCustom: isCustom,
      enableSsl: enableSsl,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MempoolServerModel &&
          runtimeType == other.runtimeType &&
          url == other.url &&
          network == other.network &&
          isCustom == other.isCustom &&
          enableSsl == other.enableSsl;

  @override
  int get hashCode =>
      url.hashCode ^ network.hashCode ^ isCustom.hashCode ^ enableSsl.hashCode;

  @override
  String toString() =>
      'MempoolServerModel(url: $url, network: $network, isCustom: $isCustom, enableSsl: $enableSsl)';
}
