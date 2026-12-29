import 'package:primitives/primitives.dart';

/// Pure domain value object for the unified Silent Payments balance.
///
/// Three figures, all from bwk, across the SP account and its sub-accounts:
///
/// [confirmedSat] is what bwk has proven in a block against the header chain.
///
/// [totalUnifiedSat] is everything the wallet holds: proven, reported in a
/// block but not proven yet, and unconfirmed. This is the balance the wallet
/// displays.
///
/// [spendableSat] is what a transaction can spend now, so it is the ceiling of
/// the send amount check. bwk does not select a silent payment coin before it
/// is proven, so this can sit below [totalUnifiedSat].
///
/// Nothing cross-checks them: the balance is built inside every session
/// snapshot and refusing one would take the whole SP session down.
class SilentBalance {
  final Sats confirmedSat;
  final Sats totalUnifiedSat;
  final Sats spendableSat;

  const SilentBalance({
    required this.confirmedSat,
    required this.totalUnifiedSat,
    required this.spendableSat,
  });
}
