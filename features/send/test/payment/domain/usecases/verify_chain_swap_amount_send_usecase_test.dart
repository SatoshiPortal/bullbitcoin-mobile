import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:spend/legacy_exceptions.dart';
import 'package:send/src/payment/domain/usecases/read_send_recipient_amount_usecase.dart';
import 'package:send/src/payment/domain/usecases/verify_chain_swap_amount_send_usecase.dart';
import 'package:swaps/swaps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRecipientAmount extends Mock
    implements ReadSendRecipientAmountUsecase {}

final _lnSend = Swap.lnSend(
  id: 'lnSendSwap01',
  keyIndex: 0,
  type: SwapType.bitcoinToLightning,
  status: SwapStatus.pending,
  network: BitcoinNetwork.mainnet,
  creationTime: DateTime.utc(2026),
  sendWalletId: 'w',
  invoice: 'lnbc1',
  paymentAddress: 'bc1plockup',
  paymentAmount: 51000,
);

void main() {
  late _MockRecipientAmount wallets;
  late VerifyChainSwapAmountSendUsecase usecase;

  void stubSent(int amount) => when(
    () => wallets.execute(
      psbtOrPset: 'psbt',
      address: 'bc1plockup',
      walletId: 'w',
    ),
  ).thenAnswer((_) async => amount);

  setUp(() {
    wallets = _MockRecipientAmount();
    usecase = VerifyChainSwapAmountSendUsecase(recipientAmount: wallets);
  });

  test('accepts a lightning lockup that pays exactly the swap', () async {
    stubSent(51000);

    await usecase.execute(psbtOrPset: 'psbt', swap: _lnSend, walletId: 'w');
  });

  test('refuses a lightning lockup that pays a different amount', () async {
    stubSent(50999);

    await expectLater(
      usecase.execute(psbtOrPset: 'psbt', swap: _lnSend, walletId: 'w'),
      throwsA(isA<SwapCreationException>()),
    );
  });

  test('the log keeps the issue name and no amount', () async {
    final directory = await Directory.systemTemp.createTemp('lockup-log-');
    addTearDown(() async {
      await log.flush();
      log = Logger.replace(directory: Directory.current);
      await directory.delete(recursive: true);
    });
    log = Logger.replace(directory: directory);
    stubSent(50999);

    await expectLater(
      usecase.execute(psbtOrPset: 'psbt', swap: _lnSend, walletId: 'w'),
      throwsA(isA<SwapCreationException>()),
    );

    final lines = await log.readLogs();
    expect(
      lines.where(
        (line) =>
            line.contains('Failed to verify swap amount (amountMismatch)'),
      ),
      isNotEmpty,
    );
    for (final line in lines) {
      expect(line, isNot(contains('50999')));
    }
  });

  test('a refusal names no amount', () async {
    stubSent(50999);

    await expectLater(
      usecase.execute(psbtOrPset: 'psbt', swap: _lnSend, walletId: 'w'),
      throwsA(
        isA<SwapCreationException>().having(
          (e) => e.toString(),
          'message',
          allOf(isNot(contains('51000')), isNot(contains('50999'))),
        ),
      ),
    );
  });

  test('refuses a receive swap, which has no lockup of ours', () async {
    final receive = Swap.lnReceive(
      id: 'lnReceive001',
      keyIndex: 0,
      type: SwapType.lightningToBitcoin,
      status: SwapStatus.pending,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      receiveWalletId: 'w',
      invoice: 'lnbc1',
    );

    await expectLater(
      usecase.execute(psbtOrPset: 'psbt', swap: receive, walletId: 'w'),
      throwsA(isA<SwapCreationException>()),
    );
    verifyZeroInteractions(wallets);
  });
}
