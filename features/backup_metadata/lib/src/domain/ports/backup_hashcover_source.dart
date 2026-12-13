import 'package:primitives/primitives.dart';

import '../entities/backup_content.dart';

/// Implemented by the Post-Apocalypse wallet to expose and restore SHRINCS state.
abstract interface class BackupHashcoverSource {
  /// The wallet's current state for [network], or null when none exists.
  Future<BackupHashcoverState?> current(BitcoinNetwork network);

  /// Emits when the state changes, like `silentChanges`.
  Stream<void> get changes;

  /// Called by restore with the backup's state; keeps the higher counter.
  Future<void> restore(BitcoinNetwork network, BackupHashcoverState state);
}
