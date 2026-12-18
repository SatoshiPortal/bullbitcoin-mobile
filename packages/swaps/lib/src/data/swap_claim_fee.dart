import 'package:fees/fees.dart';

import 'boltz_swap_repository.dart' show FastestFee;
import 'swap_integrations.dart' show fastestSwapFee;

FastestFee electrumSwapClaimFee(Fees fees) => fastestSwapFee(
  (network) => fees.estimate(network, source: FeeSource.electrum),
);
