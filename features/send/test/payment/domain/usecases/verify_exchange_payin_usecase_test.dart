import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:swaps/order_swaps.dart';
import 'package:primitives/primitives.dart';
import 'package:send/src/payment/domain/usecases/read_send_recipient_amount_usecase.dart';
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/domain/usecases/verify_exchange_payin_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRecipientAmount extends Mock
    implements ReadSendRecipientAmountUsecase {}

void main() {
  late _MockRecipientAmount repository;
  late VerifyExchangePayinUsecase usecase;

  setUp(() {
    repository = _MockRecipientAmount();
    usecase = VerifyExchangePayinUsecase(repository);
  });

  test('accepts the exact pinned Exchange payin output', () async {
    when(
      () => repository.execute(
        psbtOrPset: 'pset',
        address: 'payin-address',
        walletId: 'wallet-1',
      ),
    ).thenAnswer((_) async => 1010);

    final result = await usecase.execute(
      psbtOrPset: 'pset',
      record: _record(),
      walletId: 'wallet-1',
    );

    expect(result, isA<Ok<void, SendFailure>>());
  });

  test('rejects an amount mismatch before signing', () async {
    when(
      () => repository.execute(
        psbtOrPset: 'pset',
        address: 'payin-address',
        walletId: 'wallet-1',
      ),
    ).thenAnswer((_) async => 1009);

    final result = await usecase.execute(
      psbtOrPset: 'pset',
      record: _record(),
      walletId: 'wallet-1',
    );

    switch (result) {
      case Ok():
        fail('a payin that underpays the order must not be signed');
      case Err(:final failure):
        // Its own variant, not the shared build failure: the user is told the
        // order no longer matches, which is actionable (start again).
        expect(failure, isA<SendExchangeOrderMismatchFailure>());
    }
  });

  test('keeps the raw error text out of the persisted logs', () async {
    final directory = await Directory.systemTemp.createTemp('send-payin-log-');
    addTearDown(() async {
      await log.flush();
      await directory.delete(recursive: true);
    });
    log = Logger.replace(directory: directory);
    when(
      () => repository.execute(
        psbtOrPset: 'pset',
        address: 'payin-address',
        walletId: 'wallet-1',
      ),
    ).thenThrow(StateError('sentinel payin-address'));

    final result = await usecase.execute(
      psbtOrPset: 'pset',
      record: _record(),
      walletId: 'wallet-1',
    );

    expect(result, isA<Err<void, SendFailure>>());
    final lines = await log.readLogs();
    expect(
      lines.where((line) => line.contains('Failed to verify')),
      isNotEmpty,
    );
    for (final line in lines) {
      expect(line, isNot(contains('sentinel')));
    }
  });
}

OrderSwapRecord _record() {
  final createdAt = DateTime.utc(2026);
  return OrderSwapRecord(
    localId: 'local-1',
    purpose: OrderSwapPurpose.sendLightning,
    network: LiquidNetwork.testnet,
    inNetwork: OrderSwapNetwork.liquid,
    outNetwork: OrderSwapNetwork.lightning,
    isInAmountFixed: false,
    requestedAmountSat: BigInt.from(1000),
    sourceWalletId: 'wallet-1',
    destination: 'invoice',
    fallback: 'fallback',
    order: OrderSwap(
      orderId: 'order-1',
      orderNumber: 1,
      inNetwork: OrderSwapNetwork.liquid,
      outNetwork: OrderSwapNetwork.lightning,
      payinAmountSat: BigInt.from(1010),
      payoutAmountSat: BigInt.from(1000),
      payinCurrency: 'LBTC',
      payoutCurrency: 'BTCLN',
      payinMethod: 'Liquid',
      payoutMethod: 'Lightning',
      orderType: 'Swap',
      orderStatus: 'Awaiting payment',
      payinStatus: 'In progress',
      payoutStatus: 'Not started',
      messageCode: 'ORDER_CREATED',
      liquidAddress: 'payin-address',
      lightningInvoice: 'invoice',
      createdAt: createdAt,
      confirmationDeadline: createdAt.add(const Duration(minutes: 5)),
    ),
    createdAt: createdAt,
    localStatus: OrderSwapLocalStatus.awaitingUserConfirmation,
  );
}
