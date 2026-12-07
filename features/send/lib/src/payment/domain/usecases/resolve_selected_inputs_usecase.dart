import 'package:primitives/primitives.dart';
import 'package:coins/coins.dart' show WalletUtxo;
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:meta/meta.dart';

class ResolveSelectedInputsUsecase {
  final PayjoinSessions _payjoinSessions;

  ResolveSelectedInputsUsecase(this._payjoinSessions);

  @useResult
  Future<Result<List<WalletUtxo>, SendFailure>> execute({
    required Set<Outpoint> outpoints,
    required List<WalletUtxo> availableUtxos,
    required Network network,
  }) async {
    if (outpoints.isEmpty) {
      return const Err(SendSelectedCoinsUnavailableFailure());
    }
    // Only a Bitcoin selection can be held by Payjoin, and only by a session
    // of the same chain: an outpoint is an identity per network, so a
    // reservation on another network must not hide this wallet's coin. A
    // Liquid selection never asks, exactly as before.
    final Result<Set<Outpoint>, PayjoinFailure> reservedResult;
    switch (network) {
      case LiquidNetwork():
        reservedResult = const Ok<Set<Outpoint>, PayjoinFailure>({});
      case BitcoinNetwork bitcoin:
        reservedResult = await _payjoinSessions.reservedOutpoints(
          network: bitcoin,
        );
    }
    final Set<Outpoint> reservedOutpoints;
    switch (reservedResult) {
      case Ok(:final value):
        reservedOutpoints = value;
      case Err(:final failure):
        return Err(SendTransactionBuildFailure(failure.logMessage));
    }
    final selected = availableUtxos
        .where((utxo) => outpoints.contains((txId: utxo.txId, vout: utxo.vout)))
        .toList();
    final selectedOutpoints = <Outpoint>{
      for (final utxo in selected) (txId: utxo.txId, vout: utxo.vout),
    };
    final isAvailable =
        selectedOutpoints.length == outpoints.length &&
        selected.every((utxo) => !utxo.isFrozen) &&
        !outpoints.any(reservedOutpoints.contains);
    if (!isAvailable) {
      return const Err(SendSelectedCoinsUnavailableFailure());
    }
    return Ok(selected);
  }
}
