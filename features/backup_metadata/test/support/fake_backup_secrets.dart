import 'dart:typed_data';

import 'package:backup_metadata/src/domain/backup_metadata_failure.dart';
import 'package:backup_metadata/src/domain/entities/backup_content.dart';
import 'package:backup_metadata/src/domain/entities/backup_inventory.dart';
import 'package:backup_metadata/src/domain/ports/backup_secrets_port.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;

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

  /// Reservations made, so a test can prove a retry did not make another.
  int reservations = 0;

  /// The path each seal was asked to use, in order.
  final List<String> sealedUnder = [];

  bool failReserve = false;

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

  @override
  Future<Result<BackupSilentAccount?, BackupMetadataFailure>> silentAccount(
    BackupSessionRef session,
    BackupGroup group,
  ) async => const Ok(null);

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
  Future<Result<BackupSessionRef, BackupMetadataFailure>> session({
    BackupSession? expected,
  }) async {
    if (expected != null) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    return live.current ? Ok(live) : const Err(BackupMetadataNotReadyFailure());
  }

  @override
  Future<Result<BackupDerivation, BackupMetadataFailure>> reserveMetadataPath(
    BackupSessionRef session,
    BackupGroup group,
  ) async {
    if (!session.isCurrent || failReserve) {
      return const Err(BackupMetadataUnexpectedFailure());
    }
    reservations++;
    final reservation = BackupDerivation(
      path: "1608'/1'/$reservations'",
      application: 'backup_data',
      status: 'active',
      alias: null,
    );
    registry = [...registry, reservation];
    return Ok(reservation);
  }

  void Function()? onSeal;

  @override
  Future<Result<Uint8List, BackupMetadataFailure>> seal(
    BackupSessionRef session,
    BackupGroup group,
    Uint8List plaintext,
    BackupDerivation reservation,
  ) async {
    onSeal?.call();
    onSeal = null;
    sealedUnder.add(reservation.path);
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
