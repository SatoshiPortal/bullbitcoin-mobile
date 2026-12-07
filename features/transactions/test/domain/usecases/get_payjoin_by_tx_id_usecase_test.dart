import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/src/domain/usecases/get_payjoin_by_tx_id_usecase.dart';

class _FakeSessions extends Fake implements PayjoinSessions {
  final List<PayjoinSession> sessions;

  _FakeSessions(this.sessions);

  @override
  Future<Result<List<PayjoinSession>, PayjoinFailure>> byTransactionId(
    String txId,
  ) async => Ok(sessions.where((s) => s.originalTxId == txId).toList());
}

void main() {
  final createdAt = DateTime.utc(2026);
  final expiresAt = createdAt.add(const Duration(minutes: 1));
  final receiver = PayjoinReceiverSession(
    status: PayjoinStatus.aborted,
    id: 'receiver',
    network: BitcoinNetwork.regtest,
    walletId: 'receiving-wallet',
    createdAt: createdAt,
    expiresAt: expiresAt,
    payjoinUri: 'bitcoin:address',
    originalTransactionId: 'original',
  );
  final sender = PayjoinSenderSession(
    status: PayjoinStatus.aborted,
    uri: 'bitcoin:address',
    network: BitcoinNetwork.regtest,
    walletId: 'sending-wallet',
    createdAt: createdAt,
    expiresAt: expiresAt,
    amount: Sats.fromInt(5000),
    originalTransactionId: 'original',
  );
  final usecase = GetPayjoinByTxIdUsecase(_FakeSessions([receiver, sender]));

  test('opens the sender when both roles tracked the fallback', () async {
    expect(
      await usecase.execute('original', walletId: sender.walletId),
      isA<Ok<PayjoinSession, TransactionFailure>>().having(
        (result) => result.value,
        'session',
        same(sender),
      ),
    );
  });

  test(
    'does not open another role or wallet when the sender is missing',
    () async {
      expect(
        await usecase.execute('original', walletId: receiver.walletId),
        isA<Err<PayjoinSession, TransactionFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<TransactionNotFoundFailure>(),
        ),
      );
    },
  );
}
