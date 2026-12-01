import 'package:drift/drift.dart';

@DataClassName('AutoSwapRow')
@TableIndex(name: 'auto_swap_network', unique: true, columns: {#network})
class AutoSwap extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Liquid-network-qualified settings key (`NetworkPersistenceCode`). An
  /// autoswap moves L-BTC to BTC, so its identity is the Liquid network.
  TextColumn get network => text()();

  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  IntColumn get balanceThresholdSats => integer()();
  IntColumn get triggerBalanceSats => integer()();
  RealColumn get feeThresholdPercent => real()();
  BoolColumn get blockTillNextExecution =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get alwaysBlock => boolean().withDefault(const Constant(false))();
  TextColumn get recipientWalletId => text().nullable()();
  BoolColumn get showWarning => boolean().withDefault(const Constant(true))();
}
