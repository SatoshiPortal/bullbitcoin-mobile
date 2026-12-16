import 'package:sync/transactions.dart';
import 'package:send/src/broadcast_signed_tx/domain/reviewable_transaction.dart';

/// A Bitcoin review with one resolved input of [inputSat] and one output of
/// [outputSat].
ReviewableTransaction bitcoinReview({
  required int inputSat,
  required int outputSat,
  String txid = 'tx',
  String parentTxid = 'parent',
}) => ReviewableTransaction(
  transaction: BitcoinTransaction(
    txid: txid,
    version: 2,
    size: 200,
    vsize: 141,
    locktime: 0,
    inputs: [
      BitcoinTxInput(previousTxId: parentTxid, previousVout: 0, sequence: 0),
    ],
    outputs: [
      BitcoinTxOutput(
        valueSat: outputSat,
        index: 0,
        scriptPubKeyHex: '',
        scriptPubKeyBytes: const [],
      ),
    ],
  ),
  resolvedInputs: [
    ResolvedInput(
      valueSat: inputSat,
      previousTxId: parentTxid,
      previousVout: 0,
    ),
  ],
);
