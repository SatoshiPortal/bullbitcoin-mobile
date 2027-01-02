import 'dart:async';

import 'package:rust_bindings/bwk.dart';
import 'package:silent/src/data/datasources/bwk_sp_account_datasource.dart';

/// Stands in for bwk under the live repository: records what it is asked, and
/// reports what the test tells it to.
class FakeBwk extends BwkSpAccountDatasource {
  final events = StreamController<SpNotification>();
  final scanStarts = <int?>[];
  int stopCalls = 0;

  /// What bwk has scanned up to; null for a wallet that was never scanned.
  int? cursor;

  @override
  bool get hasSession => true;

  @override
  Stream<SpNotification> init() => events.stream;

  @override
  int? lastScannedHeight() => cursor;

  @override
  Future<void> scanContinuous({int? startHeight}) async {
    scanStarts.add(startHeight);
  }

  @override
  Future<void> stopScan() async {
    stopCalls++;
  }

  @override
  Future<void> clearScanState() async {
    cursor = null;
  }

  @override
  Future<int?> headerTip() async => headerTipValue;

  /// What the header store holds; null as long as a test does not say.
  int? headerTipValue;

  @override
  String spAddress() => 'sp1test';

  @override
  SpBalanceView unifiedBalance() => SpBalanceView(
    confirmedSat: BigInt.zero,
    totalUnifiedSat: BigInt.zero,
    spendableSat: BigInt.zero,
    lastScannedHeight: cursor,
  );
}
