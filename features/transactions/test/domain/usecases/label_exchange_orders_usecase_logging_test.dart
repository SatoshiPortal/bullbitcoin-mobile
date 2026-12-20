import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/labels.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/src/domain/entities/wallet_transaction.dart';
import 'package:transactions/src/domain/repositories/wallet_transaction_repository.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/src/domain/usecases/label_exchange_orders_usecase.dart';

class _FakeLabels extends Fake implements Labels {
  @override
  Future<Result<List<Label>, LabelFailure>> fetch({String? reference}) async =>
      const Ok(<Label>[]);
}

class _FakeWalletTransactionRepository extends Fake
    implements WalletTransactionRepository {
  _FakeWalletTransactionRepository(this.onLookup);

  final Future<Result<List<WalletTransaction>, TransactionFailure>> Function()
  onLookup;

  @override
  Future<Result<List<WalletTransaction>, TransactionFailure>>
  getWalletTransactions({
    String? txId,
    String? walletId,
    String? toAddress,
    Environment? environment,
    bool sync = false,
  }) => onLookup();
}

class _FakeBuyOrder extends Fake implements BuyOrder {
  _FakeBuyOrder({required this.orderId, required this.transactionId});

  @override
  final String orderId;

  @override
  final String? transactionId;

  @override
  OrderStatus get orderStatus => OrderStatus.completed;

  @override
  OrderType get orderType => OrderType.buy;

  @override
  String? get toAddress => 'bc1qexample';
}

void main() {
  test(
    'missing history and lookup error warnings omit orderId and raw exception',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'label-exchange-orders-log-',
      );
      addTearDown(() async {
        await log.flush();
        log = Logger.replace(directory: Directory.current);
        await directory.delete(recursive: true);
      });
      log = Logger.replace(directory: directory);

      const sentinelOrderId = 'order-sentinel-987654321';
      const sentinelErrorText = 'secret-history-lookup-detail';

      final missingHistoryUsecase = LabelExchangeOrdersUsecase(
        labelsFacade: _FakeLabels(),
        walletTransactionRepository: _FakeWalletTransactionRepository(
          () async => const Ok(<WalletTransaction>[]),
        ),
      );
      await missingHistoryUsecase.execute(
        orders: [
          _FakeBuyOrder(orderId: sentinelOrderId, transactionId: 'txid-1'),
        ],
        explicitCompletion: true,
      );

      final throwingUsecase = LabelExchangeOrdersUsecase(
        labelsFacade: _FakeLabels(),
        walletTransactionRepository: _FakeWalletTransactionRepository(
          () async => throw StateError(sentinelErrorText),
        ),
      );
      await throwingUsecase.execute(
        orders: [
          _FakeBuyOrder(orderId: sentinelOrderId, transactionId: 'txid-2'),
        ],
        explicitCompletion: true,
      );

      await log.flush();
      final text = (await log.readLogs()).join('\n');

      expect(text, contains('WARNING'));
      expect(text, contains('not labeling it'));
      expect(text, contains('StateError'));
      expect(text, isNot(contains(sentinelOrderId)));
      expect(text, isNot(contains(sentinelErrorText)));
    },
  );
}
