import 'package:backup_storage/backup_storage.dart' show BackupDestination;
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../backup_metadata_failure.dart';
import '../entities/backup_confirmation.dart';
import '../entities/backup_content.dart';
import '../entities/backup_status.dart';
import '../entities/backup_summary.dart';
import '../entities/discovered_backup.dart';
import '../ports/backup_secrets_port.dart';

abstract interface class BackupMetadataRepository {
  /// Writes a backup of the selected wallets.
  ///
  /// [automatic] is the intent of the run: a failure of an automatic run may
  /// announce itself once per incident, while a failure the user asked for
  /// never does. A completed run that saves every included wallet clears the
  /// announcement latch, whichever intent it had.
  @useResult
  Future<Result<BackupRunStatus, BackupMetadataFailure>> run({
    BackupSessionRef? session,
    bool automatic = false,
  });

  @useResult
  Future<Result<BackupRunStatus, BackupMetadataFailure>> status();

  @useResult
  Future<Result<List<DiscoveredBackup>, BackupMetadataFailure>> discover(
    BackupDestination destination,
  );

  /// Reads the journal only: whether the user turned the feature on in this
  /// view, and when a backup last became durable. It never touches storage.
  @useResult
  Future<Result<BackupSummary, BackupMetadataFailure>> summary();

  /// Grants a destination and asks the storage for the account. Nothing is
  /// selected: the result only describes what to confirm, and an interruption
  /// leaves nothing on.
  ///
  /// A destination that is already selected and still granted is reused
  /// without asking the user again, unless [reselect] asks for a new choice
  /// (first setup, another destination, a reconnection). A choice the user
  /// makes stays pending: it replaces the working grant only when [include]
  /// confirms it.
  @useResult
  Future<Result<BackupConfirmation, BackupMetadataFailure>> stage(
    BackupDestination destination,
    Set<String> groups, {
    required bool reselect,
  });

  /// Chooses the wallets of a destination that [stage] granted with none, in
  /// a second conditional write: only if the single-use identifier, the
  /// destination, the account, the generation and the session of
  /// [authorized] still hold. The identifier, the pick and the account stay
  /// those of the authorization, so the user is not asked again and the pick
  /// is still committed only by [include]. A stale [authorized] drops its own
  /// pick and fails.
  @useResult
  Future<Result<BackupConfirmation, BackupMetadataFailure>> stageGroups(
    BackupConfirmation authorized,
    Set<String> groups,
  );

  /// Drops the staged destination of [confirmation] that the user declined,
  /// and the pending choice that came with it. A confirmation that no longer
  /// matches the staged intent (replaced, or from another view) drops nothing.
  @useResult
  Future<Result<void, BackupMetadataFailure>> discardStaged(
    BackupConfirmation confirmation,
  );

  /// Turns the feature on for [groups] in one conditional write, only if the
  /// single-use identifier, the destination, the account, the generation, the
  /// session and the exact groups of [confirmation] still hold. Otherwise
  /// nothing changes.
  @useResult
  Future<Result<void, BackupMetadataFailure>> include(
    Set<String> groups,
    BackupConfirmation confirmation,
  );

  @useResult
  Future<Result<void, BackupMetadataFailure>> configure({
    required BackupDestination? destination,
    required Set<String> groups,
    required bool deleteOwnedFiles,
  });

  /// Reads the default Bitcoin wallet's latest backup file from the configured
  /// destination and returns its hashcover state, or null when the file has none.
  @useResult
  Future<Result<BackupHashcoverState?, BackupMetadataFailure>>
  readHashcoverState(BitcoinNetwork network);

  /// Returns the hashcover state confirmed on [network] by the run that
  /// produced [status], or null if none was confirmed.
  BackupHashcoverState? confirmedHashcover(
    BackupRunStatus status,
    BitcoinNetwork network,
  );
}
