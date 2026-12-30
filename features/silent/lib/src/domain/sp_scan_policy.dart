import 'package:silent/src/domain/sp_config.dart';

/// Blocks the app may scan without the user having asked. Roughly a month at
/// mainnet pace: a longer catch-up is the user's to start.
const int spAutoScanMaxBlocksBehind = 30 * SpConfig.blocksPerDay;

/// Where the scan cursor sits against the chain tip.
///
/// A null [lastScannedHeight] means the wallet was never scanned, and a null
/// [chainTip] means the header store has not reported one.
class SpScanPolicy {
  final int? lastScannedHeight;
  final int? chainTip;

  SpScanPolicy({required this.lastScannedHeight, required this.chainTip}) {
    if (lastScannedHeight != null && lastScannedHeight! < 0) {
      throw ArgumentError.value(
        lastScannedHeight,
        'lastScannedHeight',
        'Block height cannot be negative',
      );
    }
    if (chainTip != null && chainTip! < 0) {
      throw ArgumentError.value(
        chainTip,
        'chainTip',
        'Chain tip cannot be negative',
      );
    }
  }

  /// Rough time the scanned tip was reached, from how far it sits below the
  /// chain tip. No per-block timestamp is stored, so this is an estimate at
  /// mainnet pace, only indicative on networks that mine on demand.
  ///
  /// Null when there is no cursor or no known tip to measure the gap against.
  DateTime? lastScannedEstimate({DateTime? now}) {
    final last = lastScannedHeight;
    final tip = chainTip;
    if (last == null || tip == null) return null;
    final behind = tip - last;
    final blocksBehind = behind > 0 ? behind : 0;
    return (now ?? DateTime.now()).subtract(
      Duration(minutes: blocksBehind * SpConfig.minutesPerBlock),
    );
  }
}
