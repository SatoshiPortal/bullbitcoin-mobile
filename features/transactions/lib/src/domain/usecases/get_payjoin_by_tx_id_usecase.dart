import 'package:primitives/primitives.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:meta/meta.dart';

class GetPayjoinByTxIdUsecase {
  final PayjoinSessions _sessions;

  const GetPayjoinByTxIdUsecase(this._sessions);

  @useResult
  Future<Result<PayjoinSession, TransactionFailure>> execute(
    String transactionId, {
    required String walletId,
  }) async {
    switch (await _sessions.byTransactionId(transactionId)) {
      case Ok(:final value):
        // A local payment can have both roles under the same original txid.
        for (final session in value) {
          if (session is PayjoinSenderSession && session.walletId == walletId) {
            return Ok(session);
          }
        }
        return const Err(TransactionNotFoundFailure('payjoin not found'));
      case Err(:final failure):
        return Err(
          TransactionUnexpectedFailure(
            'byTransactionId failed: ${failure.runtimeType}',
          ),
        );
    }
  }
}
