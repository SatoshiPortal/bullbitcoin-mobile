import 'package:drift/drift.dart';

@DataClassName('OrderSwapRow')
@TableIndex(
  name: 'order_swaps_request_id',
  unique: true,
  columns: {#network, #requestId},
)
@TableIndex(
  name: 'order_swaps_order_id',
  unique: true,
  columns: {#network, #orderId},
)
@TableIndex(name: 'order_swaps_local_status', columns: {#localStatus})
@TableIndex(name: 'order_swaps_source_wallet', columns: {#sourceWalletId})
@TableIndex(
  name: 'order_swaps_destination_wallet',
  columns: {#destinationWalletId},
)
@TableIndex(name: 'order_swaps_bitcoin_txid', columns: {#bitcoinTransactionId})
@TableIndex(name: 'order_swaps_liquid_txid', columns: {#liquidTransactionId})
@TableIndex(
  name: 'order_swaps_local_payin_txid',
  columns: {#localPayinTransactionId},
)
class OrderSwaps extends Table {
  TextColumn get localId => text()();
  TextColumn get requestId => text().nullable()();
  TextColumn get orderId => text().nullable()();
  TextColumn get purpose => text()();

  /// The chain-qualified network of the order's on-chain leg, stored as its
  /// `Network.persistenceCode`. It is part of the order's identity: each
  /// Exchange backend allocates its own local, request and server order ids,
  /// so the same id can name one order per network.
  TextColumn get network => text()();
  TextColumn get inNetwork => text()();
  TextColumn get outNetwork => text()();
  BoolColumn get isInAmountFixed => boolean()();
  IntColumn get requestedAmountSat => integer()();
  IntColumn get quotedAmountSat => integer().nullable()();
  TextColumn get sourceWalletId => text().nullable()();
  TextColumn get destinationWalletId => text().nullable()();
  TextColumn get destination => text()();
  TextColumn get fallback => text()();
  TextColumn get bitcoinAddress => text().nullable()();
  TextColumn get liquidAddress => text().nullable()();
  TextColumn get lightningInvoice => text().nullable()();
  IntColumn get payinAmountSat => integer().nullable()();
  IntColumn get payoutAmountSat => integer().nullable()();
  TextColumn get payinCurrency => text().nullable()();
  TextColumn get payoutCurrency => text().nullable()();
  TextColumn get payinMethod => text().nullable()();
  TextColumn get payoutMethod => text().nullable()();
  TextColumn get orderType => text().nullable()();
  TextColumn get orderStatus => text().nullable()();
  TextColumn get payinStatus => text().nullable()();
  TextColumn get payoutStatus => text().nullable()();
  TextColumn get messageCode => text().nullable()();
  TextColumn get bitcoinTransactionId => text().nullable()();
  TextColumn get liquidTransactionId => text().nullable()();
  TextColumn get localPayinTransactionId => text().nullable()();
  TextColumn get signedPayinTransaction => text().nullable()();
  BoolColumn get payinIsPsbt => boolean().nullable()();
  IntColumn get orderNumber => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  DateTimeColumn get confirmationDeadline => dateTime().nullable()();
  DateTimeColumn get sentAt => dateTime().nullable()();
  TextColumn get localStatus => text()();
  DateTimeColumn get lastPolledAt => dateTime().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get serverCompletedAt => dateTime().nullable()();
  DateTimeColumn get labelsAppliedAt => dateTime().nullable()();

  /// Both Exchange backends allocate their identifiers independently, so an
  /// order is only identified within its own network. [network] comes first so
  /// an exact lookup is the efficient one.
  @override
  Set<Column<Object>> get primaryKey => {network, localId};
}
