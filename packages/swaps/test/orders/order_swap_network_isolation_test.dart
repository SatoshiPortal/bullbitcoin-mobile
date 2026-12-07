import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/order_swaps.dart';
import 'package:swaps/src/orders/data/datasources/exchange_public_api_datasource.dart';
import 'package:swaps/src/orders/data/datasources/order_swap_local_datasource.dart';
import 'package:swaps/src/orders/data/order_swap_repository_impl.dart';
import 'package:swaps/src/orders/data/order_swaps_database.dart';
import 'package:swaps/src/orders/data/order_swaps_table.drift.dart';

class _MockExchangeDatasource extends Mock
    implements ExchangePublicApiDatasource {}

void main() {
  late OrderSwapsDatabase database;
  late OrderSwapLocalDatasource local;
  late _MockExchangeDatasource testnetRemote;
  late _MockExchangeDatasource mainnetRemote;
  late OrderSwapRepositoryImpl repository;
  final now = DateTime.utc(2026, 11, 30, 12);

  setUp(() {
    database = OrderSwapsDatabase(NativeDatabase.memory());
    local = OrderSwapLocalDatasource(database);
    testnetRemote = _MockExchangeDatasource();
    mainnetRemote = _MockExchangeDatasource();
    repository = OrderSwapRepositoryImpl(
      testnetRemote,
      mainnetRemote,
      local,
      now: () => now,
    );
  });

  tearDown(() => database.close());

  /// The two Exchange backends allocate their identifiers independently, so
  /// the same local, request and server order id can name one order per
  /// network. Each row must keep its own identity.
  Future<void> saveSameOrderOnBothNetworks() async {
    for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.testnet]) {
      await local.save(_row(network: network, createdAt: now));
    }
  }

  test('keeps the same identifiers on two networks', () async {
    await saveSameOrderOnBothNetworks();

    final rows = await database.select(database.orderSwaps).get();
    expect(
      {
        for (final row in rows)
          (row.network, row.localId, row.requestId, row.orderId),
      },
      {
        (
          'bitcoinMainnet',
          'shared-order',
          'shared-request',
          'shared-server-order',
        ),
        (
          'bitcoinTestnet',
          'shared-order',
          'shared-request',
          'shared-server-order',
        ),
      },
    );
  });

  test('refuses an order lookup claimed by two networks', () async {
    await saveSameOrderOnBothNetworks();

    final read = await repository.getOrder('shared-order');
    expect(
      read,
      isA<Err<OrderSwapRecord, SwapFailure>>(),
      reason: 'an id that names two orders must never resolve to one of them',
    );

    final refreshed = await repository.refreshOrder('shared-order');
    expect(
      refreshed,
      isA<Err<OrderSwapRecord, SwapFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<SwapStorageFailure>(),
      ),
    );
    verifyZeroInteractions(testnetRemote);
    verifyZeroInteractions(mainnetRemote);
  });

  test('watches nothing for an order id claimed by two networks', () async {
    await saveSameOrderOnBothNetworks();

    await expectLater(
      repository.watchOrder('shared-order'),
      emits(
        isA<Err<OrderSwapRecord, SwapFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<SwapStorageFailure>(),
        ),
      ),
    );
  });

  test('keeps every network polling when a local id is shared', () async {
    await local.save(
      _row(network: BitcoinNetwork.mainnet, createdAt: _staleCreation(now)),
    );
    await local.save(
      _row(
        network: BitcoinNetwork.testnet,
        localStatus: OrderSwapLocalStatus.awaitingUserConfirmation,
        createdAt: now,
      ),
    );

    final pending = await repository.getPendingOrders();

    expect(
      (pending as Ok<List<OrderSwapRecord>, SwapFailure>).value
          .map((record) => record.network.persistenceCode)
          .toSet(),
      {'bitcoinMainnet', 'bitcoinTestnet'},
    );
  });

  test('deletes one network without touching the other', () async {
    await saveSameOrderOnBothNetworks();

    await local.delete(BitcoinNetwork.mainnet, 'shared-order');

    final remaining = await database.select(database.orderSwaps).get();
    expect(remaining.map((row) => row.network).toList(), ['bitcoinTestnet']);
  });
}

OrderSwapsCompanion _row({
  required Network network,
  required DateTime createdAt,
  OrderSwapLocalStatus localStatus = OrderSwapLocalStatus.creating,
}) => OrderSwapsCompanion.insert(
  localId: 'shared-order',
  requestId: const Value('shared-request'),
  orderId: const Value('shared-server-order'),
  purpose: OrderSwapPurpose.sendLightning.name,
  network: network.persistenceCode,
  inNetwork: OrderSwapNetwork.bitcoin.name,
  outNetwork: OrderSwapNetwork.lightning.name,
  isInAmountFixed: false,
  requestedAmountSat: 1000,
  sourceWalletId: const Value('wallet-1'),
  destination: 'invoice',
  fallback: 'fallback',
  payinAmountSat: const Value(1010),
  payoutAmountSat: const Value(1000),
  payinCurrency: const Value('LBTC'),
  payoutCurrency: const Value('BTCLN'),
  payinMethod: const Value('Liquid'),
  payoutMethod: const Value('Lightning'),
  orderType: const Value('Swap'),
  orderStatus: const Value('Awaiting payment'),
  payinStatus: const Value('In progress'),
  payoutStatus: const Value('In progress'),
  messageCode: const Value('ORDER_CREATED'),
  orderNumber: const Value(1),
  createdAt: createdAt,
  serverCreatedAt: Value(createdAt),
  confirmationDeadline: Value(createdAt.add(const Duration(minutes: 5))),
  localStatus: localStatus.name,
);

/// Older than the one-minute window after which an unfinished creation is
/// treated as an unknown outcome, so the polling pass re-reads the row.
DateTime _staleCreation(DateTime now) =>
    now.subtract(const Duration(minutes: 5));
