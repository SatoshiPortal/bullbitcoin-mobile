import 'package:swaps/src/orders/data/order_swaps_database.dart';
import 'package:swaps/src/orders/data/order_swaps_table.drift.dart';
import 'package:drift/drift.dart';
import 'package:primitives/primitives.dart'
    show Network, NetworkPersistenceCode;

class OrderSwapLocalDatasource {
  final OrderSwapsDatabase _database;

  const OrderSwapLocalDatasource(this._database);

  Future<void> save(OrderSwapsCompanion order) =>
      _database.into(_database.orderSwaps).insertOnConflictUpdate(order);

  /// Every row carrying [localId], across networks. An order is only
  /// identified within its network, so a caller holding no network must prove
  /// this result is unambiguous instead of acting on its first row.
  Future<List<OrderSwapRow>> getByLocalIdAnyNetwork(String localId) =>
      (_database.select(_database.orderSwaps)
            ..where((table) => table.localId.equals(localId))
            ..orderBy([(table) => OrderingTerm.asc(table.network)]))
          .get();

  /// The row carrying [localId] on [network].
  Future<OrderSwapRow?> getByLocalId(Network network, String localId) =>
      (_database.select(_database.orderSwaps)..where(
            (table) =>
                table.network.equals(network.persistenceCode) &
                table.localId.equals(localId),
          ))
          .getSingleOrNull();

  /// Every row carrying [localId], across networks, as they change. See
  /// [getByLocalIdAnyNetwork].
  Stream<List<OrderSwapRow>> watchByLocalIdAnyNetwork(String localId) =>
      (_database.select(_database.orderSwaps)
            ..where((table) => table.localId.equals(localId))
            ..orderBy([(table) => OrderingTerm.asc(table.network)]))
          .watch();

  Future<OrderSwapRow?> getMatchingActiveRequest({
    required String purpose,
    required Network network,
    required String inNetwork,
    required String outNetwork,
    required bool isInAmountFixed,
    required int requestedAmountSat,
    required String destination,
    required String? sourceWalletId,
    required Iterable<String> activeStatuses,
  }) {
    final statuses = activeStatuses.toList(growable: false);
    if (statuses.isEmpty) return Future.value();
    final query = _database.select(_database.orderSwaps)
      ..where(
        (table) =>
            table.purpose.equals(purpose) &
            table.network.equals(network.persistenceCode) &
            table.inNetwork.equals(inNetwork) &
            table.outNetwork.equals(outNetwork) &
            table.isInAmountFixed.equals(isInAmountFixed) &
            table.requestedAmountSat.equals(requestedAmountSat) &
            table.destination.equals(destination) &
            (sourceWalletId == null
                ? table.sourceWalletId.isNull()
                : table.sourceWalletId.equals(sourceWalletId)) &
            table.localStatus.isIn(statuses),
      )
      ..orderBy([(table) => OrderingTerm.asc(table.createdAt)])
      ..limit(1);
    return query.getSingleOrNull();
  }

  /// Deletes one network's order. A local id alone may name an order on
  /// several networks, so the network is required and the other rows survive.
  Future<void> delete(Network network, String localId) =>
      (_database.delete(_database.orderSwaps)..where(
            (table) =>
                table.network.equals(network.persistenceCode) &
                table.localId.equals(localId),
          ))
          .go();

  Future<List<OrderSwapRow>> getAll({String? walletId}) {
    final query = _database.select(_database.orderSwaps);
    if (walletId != null) {
      query.where(
        (table) =>
            table.sourceWalletId.equals(walletId) |
            table.destinationWalletId.equals(walletId),
      );
    }
    query.orderBy([(table) => OrderingTerm.desc(table.createdAt)]);
    return query.get();
  }

  Future<List<OrderSwapRow>> getByLocalStatuses(Iterable<String> statuses) {
    final values = statuses.toList(growable: false);
    if (values.isEmpty) return Future.value(const []);
    return (_database.select(_database.orderSwaps)
          ..where((table) => table.localStatus.isIn(values))
          ..orderBy([(table) => OrderingTerm.asc(table.createdAt)]))
        .get();
  }

  Future<List<OrderSwapRow>> getCompletedWithoutLabels(String purpose) =>
      (_database.select(_database.orderSwaps)
            ..where(
              (table) =>
                  table.purpose.equals(purpose) &
                  table.localStatus.equals('completed') &
                  table.labelsAppliedAt.isNull(),
            )
            ..orderBy([(table) => OrderingTerm.asc(table.createdAt)]))
          .get();
}
