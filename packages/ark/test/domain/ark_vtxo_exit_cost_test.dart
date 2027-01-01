import 'package:ark/ark.dart';
import 'package:ark/src/data/ark_codec.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

ArkVtxo _vtxo(int sats, int weight) => ArkVtxo(
  id: 'vtxo',
  amount: Sats.fromInt(sats),
  expiryHeight: 200,
  state: ArkVtxoState.spendable,
  exitWeight: weight,
);

void main() {
  test('a VTXO worth less than twice the fee of its exit is uneconomical', () {
    // 1,000 weight units at 5 sat/vB: 1,250 sats, twice over for the fee transactions.
    expect(_vtxo(2499, 1000).uneconomicalToExit(FeeRate(5)), true);
    expect(_vtxo(2500, 1000).uneconomicalToExit(FeeRate(5)), false);
    expect(_vtxo(2500, 1000).uneconomicalToExit(FeeRate(6)), true);
  });

  test('a VTXO of unknown exit weight is never called uneconomical', () {
    expect(_vtxo(1, 0).uneconomicalToExit(FeeRate(1000)), false);
  });

  test('the exit weight survives being stored', () {
    final stored = vtxoFromJson(vtxoToJson(_vtxo(1000, 642)));
    expect(stored.exitWeight, 642);
    expect(
      vtxoFromJson(vtxoToJson(_vtxo(1000, 642))..remove('exitWeight'))
          .exitWeight,
      0,
    );
  });
}
