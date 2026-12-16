import 'package:fees/fees.dart';
import 'package:primitives/primitives.dart';

import '../util.dart' show SwapsException;

Future<int> estimateSwapClaimFee(
  Fees fees, {
  required Network network,
  required int txSize,
}) async => switch (await fees.estimate(network, source: FeeSource.electrum)) {
  Ok(:final value) => value.toAbsolute(txSize).fastest.value.toInt(),
  Err() => throw SwapsException('Fee estimation unavailable'),
};
