import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:rust_bindings/bwk.dart';
import 'package:primitives/primitives.dart';

/// Maps the bwk FFI `SpBalanceView` to the domain [SilentBalance], so the entity
/// stays FFI-free.
abstract final class SpBalanceMapper {
  static SilentBalance toDomain(SpBalanceView view) => SilentBalance(
    confirmedSat: Sats(view.confirmedSat),
    totalUnifiedSat: Sats(view.totalUnifiedSat),
    spendableSat: Sats(view.spendableSat),
  );
}
