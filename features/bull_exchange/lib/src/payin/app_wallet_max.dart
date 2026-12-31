import 'package:exchange/exchange.dart' show BtcNetwork;
import 'package:primitives/primitives.dart' show ScriptType;

/// The most a wallet can sell, in sats: its spendable coins less a fee
/// reserve for the payin, estimated before the order exists. The payin is
/// built later at the fee picked on the review; the reserve leans high (a
/// change output, the larger input sizes) so that Max still fits a fast fee.
/// Null when nothing is left once the reserve is taken.
int? appWalletMaxSat({
  required Iterable<BigInt> spendable,
  required BtcNetwork rail,
  required ScriptType scriptType,
  required double satPerVbyte,
}) {
  final coins = spendable.where((sats) => sats > BigInt.zero).toList();
  if (coins.isEmpty || satPerVbyte <= 0) return null;
  final total = coins.fold(BigInt.zero, (sum, sats) => sum + sats);
  final vbytes = switch (rail) {
    BtcNetwork.liquid => _liquidBaseVbytes + _liquidInputVbytes * coins.length,
    BtcNetwork.bitcoin || BtcNetwork.lightning =>
      _bitcoinOverheadVbytes +
          _bitcoinInputVbytes(scriptType) * coins.length +
          2 * _bitcoinOutputVbytes,
  };
  final reserve = BigInt.from((vbytes * satPerVbyte).ceil());
  final max = total - reserve;
  return max > BigInt.zero ? max.toInt() : null;
}

/// Version, locktime, counts and the segwit marker.
const _bitcoinOverheadVbytes = 11;

/// The largest standard output (P2TR), for the deposit and the change.
const _bitcoinOutputVbytes = 43;

int _bitcoinInputVbytes(ScriptType scriptType) => switch (scriptType) {
  ScriptType.bip84 => 68,
  ScriptType.bip49 => 91,
  ScriptType.bip44 => 148,
};

/// Confidential outputs with their range and surjection proofs, the fee
/// output and the overhead, rounded up.
const _liquidBaseVbytes = 3000;
const _liquidInputVbytes = 200;
