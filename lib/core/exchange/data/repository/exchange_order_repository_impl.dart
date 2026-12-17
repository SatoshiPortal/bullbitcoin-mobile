import 'package:bb_mobile/core/errors/exchange_errors.dart';
import 'package:bb_mobile/core/exchange/data/datasources/bullbitcoin_api_datasource.dart';
import 'package:bb_mobile/core/exchange/data/datasources/bullbitcoin_api_key_datasource.dart';
import 'package:bb_mobile/core/exchange/data/services/exchange_clock_offset.dart';
import 'package:bb_mobile/core/exchange/domain/entity/order.dart';
import 'package:bb_mobile/core/exchange/domain/entity/sepa_payment_processor.dart';
import 'package:bb_mobile/core/exchange/domain/repositories/exchange_order_repository.dart';
import 'package:bb_mobile/core/utils/generic_extensions.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:bb_mobile/features/dca/domain/dca.dart';

class ExchangeOrderRepositoryImpl implements ExchangeOrderRepository {
  final BullbitcoinApiDatasource _bullbitcoinApiDatasource;
  final BullbitcoinApiKeyDatasource _bullbitcoinApiKeyDatasource;
  final bool _isTestnet;
  final ExchangeClockOffset _clockOffset;

  ExchangeOrderRepositoryImpl({
    required this._bullbitcoinApiDatasource,
    required this._bullbitcoinApiKeyDatasource,
    required this._isTestnet,
    required this._clockOffset,
  });

  @override
  Future<Order> getOrder(String orderId) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyException(
          'API key not found. Please login to your Bull Bitcoin account.',
        );
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key is inactive. Please login again to your Bull Bitcoin account.',
        );
      }

      final orderModel = await _bullbitcoinApiDatasource.getOrderSummary(
        apiKey: apiKeyModel.key,
        orderId: orderId,
      );

      return orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );
    } catch (e) {
      throw Exception('Failed to get order: $e');
    }
  }

  @override
  Future<Order?> getOrderByTxId(String txId) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null || !apiKeyModel.isActive) {
        return null;
      }

      final orderModels = await _bullbitcoinApiDatasource.listOrderSummaries(
        apiKey: apiKeyModel.key,
      );

      // A wallet transaction with no matching order is the normal case, not an
      // error, so it must not be logged as one.
      final orderModel = orderModels.firstWhereOrNull(
        (model) => model.matchesTxId(txId),
      );
      if (orderModel == null) return null;

      return orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );
    } catch (e) {
      log.severe(
        message: 'Error fetching order by txId',
        error: e,
        trace: StackTrace.current,
      );
      return null;
    }
  }

  @override
  Future<List<Order>> getOrders({
    int? limit,
    int? offset,
    OrderType? type,
  }) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null || !apiKeyModel.isActive) {
        return [];
      }

      final orderModels = await _bullbitcoinApiDatasource.listOrderSummaries(
        apiKey: apiKeyModel.key,
      );

      // Map each order on its own. The catch-all below returns an empty list, so
      // a single order the app can't map would otherwise cost the user all of
      // them.
      List<Order> orders = orderModels
          .map((model) {
            try {
              return model.toEntity(
                isTestnet: _isTestnet,
                clockOffset: _clockOffset.offset,
              );
            } catch (e, stackTrace) {
              log.severe(
                message: 'Error mapping order ${model.orderId}',
                error: e,
                trace: stackTrace,
              );
              return null;
            }
          })
          .whereType<Order>()
          .toList();

      // this filtering should also be done separately, read from disk not over network
      if (type != null) {
        switch (type) {
          case OrderType.buy:
            orders = orders.whereType<BuyOrder>().toList();
          case OrderType.sell:
            orders = orders.whereType<SellOrder>().toList();
          case OrderType.fiatPayment:
            orders = orders.whereType<FiatPaymentOrder>().toList();
          case OrderType.funding:
            orders = orders.whereType<FundingOrder>().toList();
          case OrderType.withdraw:
            orders = orders.whereType<WithdrawOrder>().toList();
          case OrderType.reward:
            orders = orders.whereType<RewardOrder>().toList();
          case OrderType.refund:
            orders = orders.whereType<RefundOrder>().toList();
          case OrderType.balanceAdjustment:
            orders = orders.whereType<BalanceAdjustmentOrder>().toList();
          case OrderType.sellUsdt:
          case OrderType.unknown:
            // Both map onto GenericOrder, so match on the type itself.
            orders = orders.where((o) => o.orderType == type).toList();
        }
      }

      // Pagination should be provided by the endpoint
      if (offset != null || limit != null) {
        final startIndex = offset ?? 0;
        final endIndex = limit != null ? startIndex + limit : orders.length;

        if (startIndex < orders.length) {
          orders = orders.sublist(startIndex, endIndex.clamp(0, orders.length));
        } else {
          orders = [];
        }
      }

      return orders;
    } catch (e) {
      log.severe(
        message: 'Error fetching orders',
        error: e,
        trace: StackTrace.current,
      );
      return [];
    }
  }

  @override
  Future<BuyOrder> placeBuyOrder({
    required String toAddress,
    required OrderAmount orderAmount,
    required FiatCurrency currency,
    required OrderBitcoinNetwork network,
    required bool isOwner,
    String? payjoinBip21,
  }) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyNotFoundException();
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyInactiveException();
      }

      final orderModel = await _bullbitcoinApiDatasource.createBuyOrder(
        apiKey: apiKeyModel.key,
        fiatCurrency: currency,
        orderAmount: orderAmount,
        network: network,
        isOwner: isOwner,
        address: payjoinBip21 == null ? toAddress : null,
        bip21URI: payjoinBip21,
      );

      final order =
          orderModel.toEntity(
                isTestnet: _isTestnet,
                clockOffset: _clockOffset.offset,
              )
              as BuyOrder;

      return order;
    } on BullBitcoinApiMinAmountException {
      rethrow;
    } on BullBitcoinApiMaxAmountException {
      rethrow;
    } on ApiKeyException {
      rethrow;
    } catch (e) {
      throw Exception('Failed to place buy order: $e');
    }
  }

  @override
  Future<Order> placeSellOrder({
    required OrderAmount orderAmount,
    required FiatCurrency currency,
    required OrderBitcoinNetwork network,
    bool usePayjoin = false,
  }) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null || !apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key not found or inactive. '
          'Please login to your Bull Bitcoin account.',
        );
      }

      final orderModel = await _bullbitcoinApiDatasource.createSellOrder(
        apiKey: apiKeyModel.key,
        fiatCurrency: currency,
        orderAmount: orderAmount,
        network: network,
        usePayjoin: usePayjoin,
      );

      final order = orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );
      if (order is! SellOrder && order is! FiatPaymentOrder) {
        throw UnexpectedOrderTypeException('SellOrder or FiatPaymentOrder');
      }

      return order;
    } on BullBitcoinApiMinAmountException {
      rethrow;
    } on BullBitcoinApiMaxAmountException {
      rethrow;
    } on ApiKeyException {
      rethrow;
    } catch (e) {
      throw Exception('Failed to place sell order: $e');
    }
  }

  /// Temporary EUR Sell counterpart to [placePayOrder] while the broader exchange refactor is underway.
  /// The duplicate entry point deliberately isolates Confidential SEPA processor selection from Pay's current contract; the refactor will consolidate these order-creation paths.
  @override
  Future<Order> placeSellToRecipientOrderV2({
    required OrderAmount orderAmount,
    required String recipientId,
    required SepaPaymentProcessor paymentProcessor,
    required OrderBitcoinNetwork network,
    bool usePayjoin = false,
  }) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null || !apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key not found or inactive. '
          'Please login to your Bull Bitcoin account.',
        );
      }

      final orderModel = await _bullbitcoinApiDatasource.createSellOrder(
        apiKey: apiKeyModel.key,
        fiatCurrency: FiatCurrency.eur,
        recipientId: recipientId,
        paymentProcessor: paymentProcessor,
        orderAmount: orderAmount,
        network: network,
        usePayjoin: usePayjoin,
      );

      // The API decides the type: a Sell for the user's own account, a Fiat
      // Payment for someone else's.
      final order = orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );
      if (order is! SellOrder && order is! FiatPaymentOrder) {
        throw const FormatException('Invalid EUR sell payout order type');
      }
      return order;
    } on BullBitcoinApiMinAmountException {
      rethrow;
    } on BullBitcoinApiMaxAmountException {
      rethrow;
    } on BullBitcoinApiConfidentialSepaNotActivatedException {
      rethrow;
    } on BullBitcoinApiOrderException {
      rethrow;
    } on ApiKeyException {
      rethrow;
    } catch (e, st) {
      Error.throwWithStackTrace(
        Exception('Failed to place EUR sell payout order (${e.runtimeType})'),
        st,
      );
    }
  }

  @override
  Future<Order> placePayOrder({
    required OrderAmount orderAmount,
    required String recipientId,
    required OrderBitcoinNetwork network,
    String? paymentDescription,
    bool usePayjoin = false,
  }) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyNotFoundException();
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyInactiveException();
      }

      final orderModel = await _bullbitcoinApiDatasource.createPayOrder(
        apiKey: apiKeyModel.key,
        orderAmount: orderAmount,
        recipientId: recipientId,
        network: network,
        paymentDescription: paymentDescription,
        usePayjoin: usePayjoin,
      );

      final order = orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );
      if (order is! FiatPaymentOrder && order is! SellOrder) {
        throw UnexpectedOrderTypeException('FiatPaymentOrder or SellOrder');
      }

      return order;
    } on BullBitcoinApiMinAmountException {
      rethrow;
    } on BullBitcoinApiMaxAmountException {
      rethrow;
    } on ApiKeyException {
      rethrow;
    } catch (e, st) {
      // Keep the original trace: see refreshPayOrder.
      Error.throwWithStackTrace(Exception('Failed to place pay order: $e'), st);
    }
  }

  @override
  Future<BuyOrder> confirmBuyOrder(String orderId) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyException(
          'API key not found. Please login to your Bull Bitcoin account.',
        );
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key is inactive. Please login again to your Bull Bitcoin account.',
        );
      }

      final orderModel = await _bullbitcoinApiDatasource.confirmOrder(
        apiKey: apiKeyModel.key,
        orderId: orderId,
      );

      final order = orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );

      if (order is! BuyOrder) {
        throw UnexpectedOrderTypeException('BuyOrder');
      }

      return order;
    } on ApiKeyException {
      rethrow;
    } catch (e) {
      throw Exception('Failed to confirm buy order: $e');
    }
  }

  @override
  Future<WithdrawOrder> confirmWithdrawOrder(String orderId) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyNotFoundException();
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyInactiveException();
      }

      final orderModel = await _bullbitcoinApiDatasource.confirmOrder(
        apiKey: apiKeyModel.key,
        orderId: orderId,
      );

      final order = orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );

      if (order is! WithdrawOrder) {
        throw UnexpectedOrderTypeException('WithdrawOrder');
      }

      return order;
    } on ApiKeyException {
      rethrow;
    } catch (e, st) {
      // Keep the original trace: the use-case logs the trace it catches, so
      // wrapping without it would point every report at this line instead of
      // at the call that actually failed.
      Error.throwWithStackTrace(
        Exception('Failed to confirm withdraw order: $e'),
        st,
      );
    }
  }

  @override
  Future<BuyOrder> refreshBuyOrder(String orderId) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyException(
          'API key not found. Please login to your Bull Bitcoin account.',
        );
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key is inactive. Please login again to your Bull Bitcoin account.',
        );
      }

      final orderModel = await _bullbitcoinApiDatasource.refreshOrder(
        apiKey: apiKeyModel.key,
        orderId: orderId,
      );

      final order = orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );

      if (order is! BuyOrder) {
        throw UnexpectedOrderTypeException('BuyOrder');
      }

      return order;
    } on ApiKeyException {
      rethrow;
    } catch (e) {
      throw Exception('Failed to refresh order: $e');
    }
  }

  @override
  Future<Order> refreshSellOrder(String orderId) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyException(
          'API key not found. Please login to your Bull Bitcoin account.',
        );
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key is inactive. Please login again to your Bull Bitcoin account.',
        );
      }

      final orderModel = await _bullbitcoinApiDatasource.refreshOrder(
        apiKey: apiKeyModel.key,
        orderId: orderId,
      );

      final order = orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );

      if (order is! SellOrder && order is! FiatPaymentOrder) {
        throw UnexpectedOrderTypeException('SellOrder or FiatPaymentOrder');
      }

      return order;
    } on ApiKeyException {
      rethrow;
    } catch (e) {
      throw Exception('Failed to refresh sell order: $e');
    }
  }

  @override
  Future<Order> refreshPayOrder(String orderId) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyNotFoundException();
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyInactiveException();
      }

      final orderModel = await _bullbitcoinApiDatasource.refreshOrder(
        apiKey: apiKeyModel.key,
        orderId: orderId,
      );

      final order = orderModel.toEntity(
        isTestnet: _isTestnet,
        clockOffset: _clockOffset.offset,
      );

      if (order is! FiatPaymentOrder && order is! SellOrder) {
        throw UnexpectedOrderTypeException('FiatPaymentOrder or SellOrder');
      }

      return order;
    } on ApiKeyException {
      rethrow;
    } catch (e, st) {
      // Keep the original trace: the use-case logs the trace it catches, so
      // wrapping without it would point every report at this line instead of
      // at the call that actually failed.
      Error.throwWithStackTrace(
        Exception('Failed to refresh pay order: $e'),
        st,
      );
    }
  }

  @override
  Future<BuyOrder> accelerateBuyOrder(String orderId) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyException(
          'API key not found. Please login to your Bull Bitcoin account.',
        );
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key is inactive. Please login again to your Bull Bitcoin account.',
        );
      }

      final orderModel = await _bullbitcoinApiDatasource.dequeueAndPay(
        apiKey: apiKeyModel.key,
        orderId: orderId,
      );

      final order =
          orderModel.toEntity(
                isTestnet: _isTestnet,
                clockOffset: _clockOffset.offset,
              )
              as BuyOrder;

      return order;
    } on ApiKeyException {
      rethrow;
    } catch (e) {
      throw Exception('Failed to dequeue and pay order: $e');
    }
  }

  @override
  Future<WithdrawOrder> placeWithdrawalOrder({
    required double fiatAmount,
    required String recipientId,
    SepaPaymentProcessor? paymentProcessor,
    String? securityQuestion,
    String? securityAnswer,
  }) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyNotFoundException();
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyInactiveException();
      }

      final orderModel = await _bullbitcoinApiDatasource.createWithdrawalOrder(
        apiKey: apiKeyModel.key,
        fiatAmount: fiatAmount,
        recipientId: recipientId,
        paymentProcessor: paymentProcessor,
        securityQuestion: securityQuestion,
        securityAnswer: securityAnswer,
      );

      final order =
          orderModel.toEntity(
                isTestnet: _isTestnet,
                clockOffset: _clockOffset.offset,
              )
              as WithdrawOrder;

      return order;
    } on BullBitcoinApiMinAmountException {
      rethrow;
    } on BullBitcoinApiMaxAmountException {
      rethrow;
    } on BullBitcoinApiConfidentialSepaNotActivatedException {
      rethrow;
    } on ApiKeyException {
      rethrow;
    } catch (_, st) {
      // Keep the original trace: see confirmWithdrawOrder. The error itself
      // is dropped because the request carries the Interac security answer.
      Error.throwWithStackTrace(
        Exception('Failed to create withdrawal order'),
        st,
      );
    }
  }

  @override
  Future<Dca> createDca({
    required double amount,
    required FiatCurrency currency,
    required DcaBuyFrequency frequency,
    required DcaNetwork network,
    required String address,
  }) async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyException(
          'API key not found. Please login to your Bull Bitcoin account.',
        );
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key is inactive. Please login again to your Bull Bitcoin account.',
        );
      }

      final dcaModel = await _bullbitcoinApiDatasource.createDca(
        amount: amount,
        currency: currency,
        frequency: frequency,
        network: network,
        address: address,
        apiKey: apiKeyModel.key,
      );

      return dcaModel.toEntity();
    } catch (e) {
      throw Exception('Failed to create DCA: $e');
    }
  }

  @override
  Future<Map<String, dynamic>> getBuyLimits() async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyException(
          'API key not found. Please login to your Bull Bitcoin account.',
        );
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key is inactive. Please login again to your Bull Bitcoin account.',
        );
      }

      return await _bullbitcoinApiDatasource.getBuyLimits(
        apiKey: apiKeyModel.key,
      );
    } catch (e) {
      throw Exception('Failed to get buy limits: $e');
    }
  }

  @override
  Future<Map<String, dynamic>> getSellLimits() async {
    try {
      final apiKeyModel = await _bullbitcoinApiKeyDatasource.get(
        isTestnet: _isTestnet,
      );

      if (apiKeyModel == null) {
        throw ApiKeyException(
          'API key not found. Please login to your Bull Bitcoin account.',
        );
      }

      if (!apiKeyModel.isActive) {
        throw ApiKeyException(
          'API key is inactive. Please login again to your Bull Bitcoin account.',
        );
      }

      return await _bullbitcoinApiDatasource.getSellLimits(
        apiKey: apiKeyModel.key,
      );
    } catch (e) {
      throw Exception('Failed to get sell limits: $e');
    }
  }
}
