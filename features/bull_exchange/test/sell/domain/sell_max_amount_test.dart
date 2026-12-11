import 'package:bull_exchange/src/sell/domain/sell_max_amount.dart';
import 'package:exchange/exchange.dart' show BtcNetwork;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show ScriptType;

void main() {
  int? max(
    List<int> coins, {
    BtcNetwork rail = BtcNetwork.bitcoin,
    ScriptType scriptType = ScriptType.bip84,
    double rate = 10,
  }) => sellMaxSat(
    spendable: [for (final sats in coins) BigInt.from(sats)],
    rail: rail,
    scriptType: scriptType,
    satPerVbyte: rate,
  );

  test('reserves the fee of every input, an output and a change', () {
    // 11 + 2 × 68 + 2 × 43 = 233 vB at 10 sat/vB.
    expect(max([100000, 50000]), 150000 - 2330);
  });

  test('legacy inputs reserve more', () {
    // 11 + 148 + 86 = 245 vB.
    expect(max([100000], scriptType: ScriptType.bip44), 100000 - 2450);
  });

  test('Liquid reserves its confidential transaction size', () {
    // (3000 + 200) vB at 0.1 sat/vB.
    expect(max([100000], rail: BtcNetwork.liquid, rate: 0.1), 100000 - 320);
  });

  test('nothing to sell when the reserve takes it all', () {
    expect(max([]), isNull);
    expect(max([1000]), isNull);
    expect(max([100000], rate: 0), isNull);
  });
}
