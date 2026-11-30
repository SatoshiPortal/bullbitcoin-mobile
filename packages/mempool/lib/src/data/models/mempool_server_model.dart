import 'package:mempool/src/data/mempool_network_code.dart';
import 'package:mempool/src/data/tables/mempool_servers_table.drift.dart';
import 'package:mempool/src/domain/entities/mempool_server.dart';

/// Pure persistence mirror of a `mempool_servers` row.
///
/// [network] holds a [MempoolNetworkCode] name. Encoding and decoding live
/// here so every write goes through one total, chain-qualified mapping, and a
/// row this build does not understand can never be turned into an entity.
class MempoolServerModel {
  final String url;
  final String network;
  final bool isCustom;
  final bool enableSsl;

  MempoolServerModel({
    required this.url,
    required this.network,
    required this.isCustom,
    this.enableSsl = true,
  });

  factory MempoolServerModel.fromSqlite(MempoolServerRow row) {
    return MempoolServerModel(
      url: row.url,
      network: row.network,
      isCustom: row.isCustom,
      enableSsl: row.enableSsl,
    );
  }

  /// Encodes [entity] for storage, or `null` when Mempool has no public
  /// explorer for its network.
  static MempoolServerModel? fromEntity(MempoolServer entity) {
    final code = MempoolNetworkCode.encode(entity.network);
    if (code == null) return null;
    return MempoolServerModel(
      url: entity.url,
      network: code.code,
      isCustom: entity.isCustom,
      enableSsl: entity.enableSsl,
    );
  }

  MempoolServerRow toSqlite() {
    return MempoolServerRow(
      url: url,
      network: network,
      isCustom: isCustom,
      enableSsl: enableSsl,
    );
  }

  /// Decodes the row into a domain entity, or `null` when [network] is a code
  /// this build does not know.
  MempoolServer? toEntity() {
    final code = MempoolNetworkCode.tryFromCode(network);
    if (code == null) return null;
    return MempoolServer.existing(
      url: url,
      network: code.network,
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
