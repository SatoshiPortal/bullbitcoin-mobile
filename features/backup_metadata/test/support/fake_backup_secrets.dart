import 'dart:typed_data';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/setup.dart';
import 'package:primitives/primitives.dart';

/// The journal key of the tests: a fixed raw SQLCipher key.
Future<String?> testJournalKey() async => "x'${'ab' * 32}'";

/// A session that a test can end.
final class FakeSession implements BackupSessionRef {
  @override
  final String view;

  bool current = true;

  FakeSession(this.view);

  @override
  bool get isCurrent => current;
}

/// A Secrets port with a movable session and a recorded restore.
final class FakeBackupSecrets implements BackupSecretsPort {
  FakeSession live;
  List<BackupDerivation> registry;

  final List<BackupContent> restored = [];
  bool failRestore = false;

  /// Runs after the restore wrote, before it returns.
  void Function()? onRestore;
  SecretsRestoreReport report = const SecretsRestoreReport(
    walletsMatched: 0,
    walletsUnmatched: 0,
    walletLabelsApplied: 0,
    walletBirthdaysApplied: 0,
    derivationsAdded: 0,
    derivationsUpdated: 0,
  );

  String? authenticatingParent;

  FakeBackupSecrets({String view = 'scope', this.registry = const []})
    : live = FakeSession(view);

  /// Ends the live session and opens another one, on [view] or the same view.
  void reopen([String? view]) {
    live.current = false;
    live = FakeSession(view ?? live.view);
  }

  /// Ends the live session for good, as a lock does.
  void lock() => live.current = false;

  @override
  Future<Result<BackupSessionRef, BackupMetadataFailure>> session() async =>
      live.current ? Ok(live) : const Err(BackupMetadataNotReadyFailure());

  void Function()? onSeal;

  @override
  Future<Result<Uint8List, BackupMetadataFailure>> seal(
    BackupSessionRef session,
    BackupGroup group,
    Uint8List plaintext,
  ) async {
    onSeal?.call();
    onSeal = null;
    return Ok(plaintext);
  }

  @override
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
  ) async => Ok((
    entries: [
      for (final bytes in envelopes)
        if (authenticatingParent case final parent?
            when parents.contains(parent))
          (parent: parent, plaintext: bytes)
        else if (parents.length == 1)
          (parent: parents.single, plaintext: bytes)
        else
          null,
    ],
    incomplete: false,
  ));

  @override
  Future<Result<List<BackupDerivation>, BackupMetadataFailure>> derivations(
    BackupSessionRef session,
    BackupGroup group,
  ) async => Ok(registry);

  @override
  Future<Result<SecretsRestoreReport, BackupMetadataFailure>> restore(
    BackupSessionRef session,
    BackupGroup group,
    BackupContent content,
  ) async {
    restored.add(content);
    onRestore?.call();
    if (failRestore) return const Err(BackupMetadataUnexpectedFailure());
    return Ok(report);
  }
}
