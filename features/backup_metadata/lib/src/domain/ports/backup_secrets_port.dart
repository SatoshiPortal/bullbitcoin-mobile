import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

import '../backup_metadata_failure.dart';
import '../entities/backup_content.dart';
import '../entities/backup_inventory.dart';

/// What a restore changed in the Secrets inventory, per owner.
final class SecretsRestoreReport {
  final int walletsMatched;
  final int walletsUnmatched;
  final int walletLabelsApplied;
  final int walletBirthdaysApplied;
  final int derivationsAdded;
  final int derivationsUpdated;

  /// The registry conflicted with this phone's records and nothing of it
  /// was written.
  final bool derivationsRefused;
  final BackupMetadataFailure? interruption;

  const SecretsRestoreReport({
    required this.walletsMatched,
    required this.walletsUnmatched,
    required this.walletLabelsApplied,
    required this.walletBirthdaysApplied,
    required this.derivationsAdded,
    required this.derivationsUpdated,
    this.derivationsRefused = false,
    this.interruption,
  });
}

/// The live session an operation belongs to: the durable view it reads and
/// whether the authority still holds the exact generation it was issued in.
///
/// Every effect (journal write, upload, deletion, an owner's write, the
/// delivery of a discovery or a preview) asks [isCurrent] immediately before
/// it starts. A lock ends it for good, and reopening the same view is a new
/// session.
abstract interface class BackupSessionRef {
  /// Identifies the view to partition state by. It grants nothing.
  String get view;

  bool get isCurrent;
}

typedef OpenedBackup = ({Uint8List plaintext, String parent});

/// The Secrets owner's side of a metadata backup: the BIP85 registry, the
/// public wallet match and the session. Secrets owns all seed access.
abstract interface class BackupSecretsPort {
  /// The live session, or exactly [expected] without adopting a later view.
  @useResult
  Future<Result<BackupSessionRef, BackupMetadataFailure>> session({
    BackupSession? expected,
  });

  /// Reserves the `backup_data` path the next envelope of [group] is sealed
  /// under.
  ///
  /// The reservation is recorded before it is used, so the serialized registry
  /// can name it and a retry keeps sealing the same plaintext under the same
  /// path instead of reserving another. Fresh random index every call; a
  /// watch-only group, a parent outside the view or a locked inventory refuses.
  @useResult
  Future<Result<BackupDerivation, BackupMetadataFailure>> reserveMetadataPath(
    BackupSessionRef session,
    BackupGroup group,
  );

  /// Encrypts once for a seed held by this exact live view, under the
  /// [reservation] the caller serialized in [plaintext].
  ///
  /// Secrets refuses a path it did not record for this group's seed, so an
  /// envelope never carries a key path its own registry does not name.
  @useResult
  Future<Result<Uint8List, BackupMetadataFailure>> seal(
    BackupSessionRef session,
    BackupGroup group,
    Uint8List plaintext,
    BackupDerivation reservation,
  );

  @useResult
  Future<
    Result<
      ({List<OpenedBackup?> entries, bool incomplete}),
      BackupMetadataFailure
    >
  >
  open(
    BackupSessionRef session,
    List<Uint8List> envelopes,
    Set<String> parents,
  );

  @useResult
  Future<Result<BackupSilentAccount?, BackupMetadataFailure>> silentAccount(
    BackupSessionRef session,
    BackupGroup group,
  );

  /// The recorded BIP85 children of the group's seed; empty for watch-only.
  @useResult
  Future<Result<List<BackupDerivation>, BackupMetadataFailure>> derivations(
    BackupSessionRef session,
    BackupGroup group,
  );

  /// Applies the wallet metadata and the registry of [content] to [group] and
  /// reports each owner's share. Public wallets are matched by network and
  /// descriptors; the registry is merged monotonically, all or nothing.
  /// Idempotent: a second call changes nothing more. Refused once [session]
  /// is no longer current.
  @useResult
  Future<Result<SecretsRestoreReport, BackupMetadataFailure>> restore(
    BackupSessionRef session,
    BackupGroup group,
    BackupContent content,
  );
}
