import 'dart:convert';

import 'package:bbx_api/bbx_api.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'fake_http.dart';
import 'result_helpers.dart';

void main() {
  group('OrderSummary codec', () {
    test('round-trips every populated field with typed equivalence', () {
      const original = OrderSummary(
        orderId: 'ord-1',
        orderType: 'Buy Bitcoin',
        orderSubtype: 'DCA',
        orderNumber: 42,
        exchangeRateAmount: 135000.5,
        exchangeRateCurrency: 'CAD',
        indexRateAmount: 134500.25,
        indexRateCurrency: 'CAD',
        payinAmount: 100.0,
        payinCurrency: 'CAD',
        payoutAmount: 0.00074,
        payoutCurrency: 'BTC',
        orderStatus: 'In progress',
        payinStatus: 'Completed',
        payoutStatus: 'Scheduled',
        scheduledPayoutTime: '2026-12-28T20:00:00Z',
        createdAt: '2026-12-28T18:00:00Z',
        completedAt: '2026-12-28T19:00:00Z',
        message: OrderMessage(
          code: 'PAYOUT_PROCESSING_DELAYED',
          message: 'Delayed',
        ),
        sentAt: '2026-12-28T18:05:00Z',
        payinMethod: 'CAD Balance',
        payoutMethod: 'Bitcoin On-Chain',
        triggerType: 'MANUAL',
        confirmationDeadline: '2026-12-28T18:10:00Z',
        bitcoinTransactionId: 'btc-txid',
        lnUrl: 'lnurl1test',
        lightningVoucherExpiresAt: '2026-12-29T18:00:00Z',
        isPPBitcoinOutUpdatable: true,
        payinAmountChanged: OrderPayinAmountChanged(
          requestedAmount: 100.0,
          receivedAmount: 99.5,
        ),
        lightningInvoice: 'lnbc1test',
        bitcoinAddress: 'bc1qtest',
        liquidAddress: 'lq1qtest',
        liquidTransactionId: 'liq-txid',
        lightningAddress: 'alice@example.com',
        beneficiaryName: 'Alice',
        beneficiaryLabel: 'My Account',
        beneficiaryAccountNumber: '123456',
        beneficiaryETransferAddress: 'alice@bank.example',
        securityQuestion: 'Q?',
        securityAnswer: 'A!',
        paymentDescription: 'Memo',
        unbatchedBuyOnchainFees: 1200.0,
        bip21URI: 'bitcoin:bc1qtest?amount=0.00074',
        payjoinDetails: OrderPayjoinDetails(txid: 'pj-txid'),
        referenceNumber: 'REF-1',
        originName: 'Bob',
        originCedula: 'CED-1',
      );

      final encoded = jsonDecode(
        jsonEncode(encodeOrderSummary(original)),
      ) as Map<String, dynamic>;
      final decoded = valueOf(decodeOrderSummary(encoded));

      expect(decoded.orderId, original.orderId);
      expect(decoded.orderType, original.orderType);
      expect(decoded.orderSubtype, original.orderSubtype);
      expect(decoded.orderNumber, original.orderNumber);
      expect(decoded.exchangeRateAmount, original.exchangeRateAmount);
      expect(decoded.exchangeRateCurrency, original.exchangeRateCurrency);
      expect(decoded.indexRateAmount, original.indexRateAmount);
      expect(decoded.indexRateCurrency, original.indexRateCurrency);
      expect(decoded.payinAmount, original.payinAmount);
      expect(decoded.payinCurrency, original.payinCurrency);
      expect(decoded.payoutAmount, original.payoutAmount);
      expect(decoded.payoutCurrency, original.payoutCurrency);
      expect(decoded.orderStatus, original.orderStatus);
      expect(decoded.payinStatus, original.payinStatus);
      expect(decoded.payoutStatus, original.payoutStatus);
      expect(decoded.scheduledPayoutTime, original.scheduledPayoutTime);
      expect(decoded.createdAt, original.createdAt);
      expect(decoded.completedAt, original.completedAt);
      expect(decoded.message?.code, original.message?.code);
      expect(decoded.message?.message, original.message?.message);
      expect(decoded.sentAt, original.sentAt);
      expect(decoded.payinMethod, original.payinMethod);
      expect(decoded.payoutMethod, original.payoutMethod);
      expect(decoded.triggerType, original.triggerType);
      expect(decoded.confirmationDeadline, original.confirmationDeadline);
      expect(decoded.bitcoinTransactionId, original.bitcoinTransactionId);
      expect(decoded.lnUrl, original.lnUrl);
      expect(
        decoded.lightningVoucherExpiresAt,
        original.lightningVoucherExpiresAt,
      );
      expect(decoded.isPPBitcoinOutUpdatable, original.isPPBitcoinOutUpdatable);
      expect(
        decoded.payinAmountChanged?.requestedAmount,
        original.payinAmountChanged?.requestedAmount,
      );
      expect(
        decoded.payinAmountChanged?.receivedAmount,
        original.payinAmountChanged?.receivedAmount,
      );
      expect(decoded.lightningInvoice, original.lightningInvoice);
      expect(decoded.bitcoinAddress, original.bitcoinAddress);
      expect(decoded.liquidAddress, original.liquidAddress);
      expect(decoded.liquidTransactionId, original.liquidTransactionId);
      expect(decoded.lightningAddress, original.lightningAddress);
      expect(decoded.beneficiaryName, original.beneficiaryName);
      expect(decoded.beneficiaryLabel, original.beneficiaryLabel);
      expect(
        decoded.beneficiaryAccountNumber,
        original.beneficiaryAccountNumber,
      );
      expect(
        decoded.beneficiaryETransferAddress,
        original.beneficiaryETransferAddress,
      );
      expect(decoded.securityQuestion, original.securityQuestion);
      expect(decoded.securityAnswer, original.securityAnswer);
      expect(decoded.paymentDescription, original.paymentDescription);
      expect(decoded.unbatchedBuyOnchainFees, original.unbatchedBuyOnchainFees);
      expect(decoded.bip21URI, original.bip21URI);
      expect(decoded.payjoinDetails?.txid, original.payjoinDetails?.txid);
      expect(decoded.referenceNumber, original.referenceNumber);
      expect(decoded.originName, original.originName);
      expect(decoded.originCedula, original.originCedula);
    });

    test('round-trips minimal order with nulls', () {
      const minimal = OrderSummary(
        orderId: 'ord-min',
        orderType: 'Reward',
        orderNumber: 1,
        createdAt: '2026-12-28T18:00:00Z',
      );

      final decoded = valueOf(decodeOrderSummary(encodeOrderSummary(minimal)));
      expect(decoded.orderId, 'ord-min');
      expect(decoded.orderType, 'Reward');
      expect(decoded.orderNumber, 1);
      expect(decoded.createdAt, '2026-12-28T18:00:00Z');
      expect(decoded.message, isNull);
      expect(decoded.payjoinDetails, isNull);
    });

    test('returns BbxResponseFormatFailure on malformed JSON', () {
      final result = decodeOrderSummary(const {'orderId': 123});
      expect(result, isA<Err<OrderSummary, BbxResponseFormatFailure>>());
    });
  });

  group('LimitOrder codec', () {
    test('round-trips every populated field with typed equivalence', () {
      const original = LimitOrder(
        limitOrderId: 'lo-1',
        limitOrderNumber: 'LO-100',
        fiatAmount: '250.00',
        currencyCode: 'CAD',
        limitPrice: '120000.00',
        estimatedBtcAmount: '0.00208333',
        status: 'ACTIVE',
        createdAt: '2026-12-28T18:00:00Z',
        expiresAt: '2027-01-28T18:00:00Z',
        executedAt: '2026-12-28T19:00:00Z',
        cancelledAt: '2026-12-28T19:30:00Z',
        executedOrderId: 'ord-exec-1',
        address: 'bc1qlimit',
      );

      final encoded = jsonDecode(
        jsonEncode(encodeLimitOrder(original)),
      ) as Map<String, dynamic>;
      final decoded = valueOf(decodeLimitOrder(encoded));

      expect(decoded.limitOrderId, original.limitOrderId);
      expect(decoded.limitOrderNumber, original.limitOrderNumber);
      expect(decoded.fiatAmount, original.fiatAmount);
      expect(decoded.currencyCode, original.currencyCode);
      expect(decoded.limitPrice, original.limitPrice);
      expect(decoded.estimatedBtcAmount, original.estimatedBtcAmount);
      expect(decoded.status, original.status);
      expect(decoded.createdAt, original.createdAt);
      expect(decoded.expiresAt, original.expiresAt);
      expect(decoded.executedAt, original.executedAt);
      expect(decoded.cancelledAt, original.cancelledAt);
      expect(decoded.executedOrderId, original.executedOrderId);
      expect(decoded.address, original.address);
    });

    test('returns BbxResponseFormatFailure on malformed JSON', () {
      final result = decodeLimitOrder(const {'limitOrderId': null});
      expect(result, isA<Err<LimitOrder, BbxResponseFormatFailure>>());
    });
  });

  group('listLimitOrders requireElements', () {
    test('rejects missing elements when requireElements is true', () async {
      final http = FakeHttp(body: {'result': const <String, Object?>{}});
      final client = bbx(http);
      addTearDown(client.dispose);

      final failure = await failedCall(
        client.orderTriggers.listLimitOrders(requireElements: true),
      );
      expect(failure, isA<BbxResponseFormatFailure>());
    });

    test('rejects blank limitOrderId when requireElements is true', () async {
      final http = FakeHttp(
        body: {
          'result': {
            'elements': [
              {
                'limitOrderId': '   ',
                'fiatAmount': '100',
                'currencyCode': 'CAD',
                'limitPrice': '100000',
                'estimatedBtcAmount': '0.001',
                'status': 'ACTIVE',
                'createdAt': '2026-12-28T18:00:00Z',
                'expiresAt': '2027-01-28T18:00:00Z',
              },
            ],
          },
        },
      );
      final client = bbx(http);
      addTearDown(client.dispose);

      final failure = await failedCall(
        client.orderTriggers.listLimitOrders(requireElements: true),
      );
      expect(failure, isA<BbxResponseFormatFailure>());
    });

    test(
      'accepts explicit empty elements list when requireElements is true',
      () async {
        final http = FakeHttp(
          body: {
            'result': {'elements': const <Object>[]},
          },
        );
        final client = bbx(http);
        addTearDown(client.dispose);

        final orders = valueOf(
          await client.orderTriggers.listLimitOrders(requireElements: true),
        );
        expect(orders, isEmpty);
      },
    );
  });
}
