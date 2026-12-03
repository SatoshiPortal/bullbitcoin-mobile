import 'package:primitives/primitives.dart';

import '../coin_freezes.dart';
import '../sync_failure.dart';

/// Where user freezes are kept. The app implements it over its labels store,
/// as BIP329 output records that say `spendable: false`; any text they carry is
/// kept, since the flag alone is the freeze. Sync is its only writer, from the
/// foreground.
///
/// A store that cannot be read or written answers an [Err], never an empty
/// list: a coin is never taken for unfrozen because the store failed.
abstract interface class FreezeStorePort {
  /// Every row, empty and repeated origins included, from one read.
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll();

  /// Freezes [rows] in one commit: an outpoint that already has output records
  /// takes the flag on them (keeping their text), and a row already frozen is
  /// kept as it is.
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows);

  /// Lifts the freeze of each outpoint, whatever its origin, in one commit:
  /// labelled output records keep their text and only lose the flag, and a
  /// textless freeze marker is deleted.
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints);
}
