import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:labels/backup.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:crypto/crypto.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show BackupSession;
import 'package:sqlite3/sqlite3.dart';

import '../domain/backup_metadata_failure.dart';
import '../domain/entities/backup_confirmation.dart';
import '../domain/entities/backup_content.dart';
import '../domain/entities/backup_inventory.dart';
import '../domain/entities/backup_status.dart';
import '../domain/entities/backup_summary.dart';
import '../domain/entities/discovered_backup.dart';
import '../domain/entities/drive_backup_creation.dart';
import '../domain/entities/drive_restore_scope.dart';
import '../domain/ports/backup_attention_port.dart';
import '../domain/ports/backup_inventory_port.dart';
import '../domain/ports/backup_labels_port.dart';
import '../domain/ports/backup_secrets_port.dart';
import '../domain/repositories/backup_metadata_codec.dart';
import '../domain/repositories/backup_metadata_repository.dart';
import '../domain/repositories/drive_backup_repository.dart';
import '../domain/content_sanitizer.dart';
import 'backup_content_localizer.dart';
import 'backup_metadata_store.dart';

const backupMetadataNamePrefix = 'bull-data-';
const backupMetadataMimeType = 'application/vnd.bull.metadata+json';
const backupMetadataMaxBytes = 4 * 1024 * 1024;

final class BackupMetadataRepositoryImpl
    implements BackupMetadataRepository, DriveBackupRepository {
  final BackupMetadataStore _store;
  final BackupInventoryPort _inventory;
  final BackupLabelsPort _labels;
  final BackupSecretsPort _secrets;
  final BackupMetadataCodec _codec;
  final Map<BackupDestination, BackupStorage> _storages;

  /// Announces a claimed incident outside the journal guard. Null when the
  /// composition shows no alert.
  final BackupAttentionPort? _attention;

  /// The failures of the last automatic run, per view: a failure is logged
  /// when it first appears, not on every run that repeats it.
  final Map<String, Set<String>> _failing = {};
  final Set<String> _busyViews = {};

  // Run and read operations share the same journal guard. Queue them before
  // acquiring it so a slow provider cannot exhaust this engine's timeout.
  Future<void> _inspectionTail = Future.value();

  /// Picks the user just made that no staged intent refers to yet: reconciling
  /// must not mistake them for abandoned ones.
  final Set<String> _inFlight = {};

  /// Names this engine in the journal's picking mark, so it can tell its own
  /// mark from another engine's.
  final String _engine = randomHex(8);
  final DateTime Function() _now;

  /// How long another engine's mark protects its pick: the picker's own
  /// deadline and the staging after it, with margin.
  static const _pickingWindow = Duration(minutes: 5);
  static const _retainedGenerations = 3;

  BackupMetadataRepositoryImpl({
    required this._store,
    required this._inventory,
    required this._labels,
    required this._secrets,
    required this._codec,
    required Iterable<BackupStorage> storages,
    this._attention,
    DateTime Function()? now,
  }) : _storages = {
         for (final storage in storages) storage.destination: storage,
       },
       _now = now ?? DateTime.now;

  @override
  Future<Result<BackupRunStatus, BackupMetadataFailure>> run({
    BackupSessionRef? session,
    bool automatic = false,
    bool verifyRemote = false,
  }) => _serializeInspection(() async {
    if (session != null && !session.isCurrent) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    BackupSessionRef? claimed;
    final result = await _inspect(
      write: true,
      opened: session,
      automatic: automatic,
      allowLocalCheck: automatic && !verifyRemote,
      onAttentionClaimed: (live) => claimed = live,
    );
    final live = claimed;
    // The claim is committed; the alert is announced outside the guard and
    // never changes the result of the run.
    if (live != null) await _announceAttention(live);
    return result;
  });

  @override
  Future<Result<BackupRunStatus, BackupMetadataFailure>> status() =>
      _serializeInspection(() => _inspect(write: false));

  Future<T> _serializeInspection<T>(Future<T> Function() action) async {
    final previous = _inspectionTail;
    final finished = Completer<void>();
    _inspectionTail = finished.future;
    await previous;
    try {
      return await action();
    } finally {
      finished.complete();
    }
  }

  Future<Result<BackupRunStatus, BackupMetadataFailure>> _inspect({
    required bool write,
    BackupSessionRef? opened,
    bool automatic = false,
    bool allowLocalCheck = false,
    void Function(BackupSessionRef live)? onAttentionClaimed,
  }) => _lockedInspection(opened, write, (state, live) async {
    final (:status, :localOnly) = await _inspectStatus(
      state,
      live,
      write,
      allowLocalCheck: allowLocalCheck,
    );
    if (write && !localOnly) {
      _settleAttention(
        state,
        live,
        status,
        automatic: automatic,
        onClaimed: onAttentionClaimed,
      );
    }
    return status;
  });

  Future<({BackupRunStatus status, bool localOnly})> _inspectStatus(
    BackupMetadataState state,
    BackupSessionRef live,
    bool write, {
    BackupInventory? capturedInventory,
    bool allowLocalCheck = false,
  }) async {
    _admit(live);
    // Whatever an interruption left, settled against what the journal says.
    await _settleAll(state, live.view);
    final BackupInventory inventory =
        capturedInventory ?? _value(await _inventory.read(), 'inventory.read');
    final selection = state.selection;
    final prepared = <BackupGroup, _GroupCapture>{};
    final automaticDrive =
        allowLocalCheck &&
        selection.destination == BackupDestination.googleDrive &&
        selection.groups.isNotEmpty;
    if (automaticDrive) {
      _admit(live);
      // Prepare under this view's guard.
      // The plaintext stays in this inspection and the remote path can reuse it.
      for (final group in inventory.groups) {
        if (selection.groups.contains(group.id) && !group.ambiguous) {
          prepared[group] = await _captureGroup(live, group);
          _admit(live);
        }
      }
      final local = _unchangedDriveStatus(
        state,
        selection,
        inventory,
        prepared,
      );
      if (local != null) return (status: local, localOnly: true);
    }
    final status = await _inspectRemote(
      state,
      live,
      write,
      inventory,
      selection,
      prepared,
    );
    return (status: status, localOnly: false);
  }

  BackupRunStatus? _unchangedDriveStatus(
    BackupMetadataState state,
    BackupSelection selection,
    BackupInventory inventory,
    Map<BackupGroup, _GroupCapture> captures,
  ) {
    const destination = BackupDestination.googleDrive;
    final account = selection.account;
    if (account == null ||
        !_storages.containsKey(destination) ||
        selection.pendingToken != null ||
        selection.pendingPick != null ||
        selection.pickingUntil?.isAfter(_now()) == true ||
        state.attentionClaimed) {
      return null;
    }

    final remaining = selection.groups.toSet();
    final groups = <BackupGroupStatus>[];
    var unattributedCount = 0;
    for (final group in inventory.groups) {
      if (!selection.groups.contains(group.id)) {
        groups.add(BackupGroupStatus(group: group, included: false));
        continue;
      }
      final capture = captures[group];
      if (!remaining.remove(group.id) || capture is! _PreparedGroup) {
        return null;
      }
      final scope = (
        destination: destination,
        account: account,
        group: group.id,
        lineage: selection.lineage,
        generation: selection.generation,
      );
      final verified = state.verified(scope);
      final latest = verified.firstOrNull;
      // A reserved path can outlive a failure before any intent was written.
      // Excess generations can still require retention cleanup.
      if (latest == null ||
          latest.digest != capture.backup.digest ||
          verified.length > _retainedGenerations ||
          state.intent(scope) != null ||
          state.metadataPath(scope) != null) {
        return null;
      }
      unattributedCount = max(unattributedCount, capture.counts.unattributed);
      groups.add(
        BackupGroupStatus(
          group: group,
          included: true,
          lastDurableBackup: latest.verifiedAt,
          previousVersionKept: verified.length > 1,
          excluded: capture.counts.excluded,
        ),
      );
    }
    if (remaining.isNotEmpty) return null;
    return BackupRunStatus(
      destination: destination,
      groups: List.unmodifiable(groups),
      unsupported: inventory.unsupported,
      unattributedCount: unattributedCount,
      account: account,
      accountName: selection.accountName,
    );
  }

  Future<_GroupCapture> _captureGroup(
    BackupSessionRef live,
    BackupGroup group,
  ) async {
    var counts = (unattributed: 0, skipped: 0, excluded: 0);
    try {
      final labels = _value(
        await _labels.capture(live, group),
        'labels.capture',
      );
      counts = (
        unattributed: labels.unattributedCount,
        skipped: labels.skippedCount,
        excluded: 0,
      );
      if (labels.skippedCount > 0) {
        throw const _OperationFailure.unexpected(
          reason: BackupActionReason.incompleteCapture,
        );
      }
      final content = sanitizeContent(
        BackupContent(
          labels: labels,
          silentAccount: _value(
            await _secrets.silentAccount(live, group),
            'silent.capture',
          ),
          wallets: group.wallets,
          derivations: _value(
            await _secrets.derivations(live, group),
            'secrets.derivations',
          ),
        ),
      );
      counts = (
        unattributed: counts.unattributed,
        skipped: counts.skipped,
        excluded: content.excluded,
      );
      final backup = _value(
        await _codec.prepare(group, content),
        'codec.prepare',
      );
      return _PreparedGroup(counts, content, backup);
    } on Exception catch (error, stackTrace) {
      return _FailedCapture(counts, error, stackTrace);
    }
  }

  Future<BackupRunStatus> _inspectRemote(
    BackupMetadataState state,
    BackupSessionRef live,
    bool write,
    BackupInventory inventory,
    BackupSelection selection,
    Map<BackupGroup, _GroupCapture> captures,
  ) async {
    final seen = <String>{};
    final destination = selection.destination;
    final hasSelectedGroup = inventory.groups.any(
      (group) => selection.groups.contains(group.id),
    );
    if (destination == null || !hasSelectedGroup) {
      return BackupRunStatus(
        destination: destination,
        groups: [
          for (final group in inventory.groups)
            BackupGroupStatus(group: group, included: false),
        ],
        unsupported: inventory.unsupported,
        unattributedCount: 0,
        account: selection.account,
        accountName: selection.accountName,
      );
    }

    // Only the automatic Drive preflight populates captures before inspection.
    final ranDrivePreflight = captures.isNotEmpty;
    StorageSession? authorized;
    try {
      final session = await _authorize(
        destination,
        view: live.view,
        interactive: false,
      );
      authorized = session;
      if (session.account.id != selection.account) {
        // The account behind the grant is not the one the user confirmed:
        // nothing is sent until they choose again (reconnect).
        throw const _OperationFailure(
          BackupMetadataAccountChangedFailure(),
          BackupActionReason.accountChanged,
        );
      }
      _admit(live);
      final listed = await _list(session);
      final groups = <BackupGroupStatus>[];
      var unattributedCount = 0;
      for (final group in inventory.groups) {
        if (!selection.groups.contains(group.id)) {
          groups.add(BackupGroupStatus(group: group, included: false));
          continue;
        }
        if (group.ambiguous) {
          // The visible inventory contains duplicate account descriptors.
          groups.add(
            BackupGroupStatus(
              group: group,
              included: true,
              pendingChanges: true,
              failure: const BackupMetadataIncompatibleFailure(),
              actionNeeded: BackupActionReason.ambiguous,
            ),
          );
          continue;
        }
        final scope = (
          destination: destination,
          account: session.account.id,
          group: group.id,
          lineage: selection.lineage,
          generation: selection.generation,
        );
        var skipped = 0;
        var excluded = 0;
        BackupMetadataFailure? failure;
        BackupActionReason? reason;
        String? digest;
        List<BackupGeneration>? durable;
        try {
          if (write) {
            await _reconcile(state, live, scope, session, listed);
          }
          final captured =
              captures.remove(group) ?? await _captureGroup(live, group);
          unattributedCount = max(
            unattributedCount,
            captured.counts.unattributed,
          );
          skipped = captured.counts.skipped;
          excluded = captured.counts.excluded;
          final (content, backup) = switch (captured) {
            _PreparedGroup(:final content, :final backup) => (content, backup),
            _FailedCapture(:final error, :final stackTrace) =>
              Error.throwWithStackTrace(error, stackTrace),
          };
          var prepared = backup;
          if (write && state.intent(scope) == null) {
            _admit(live);
            final latest = state.verified(scope).firstOrNull;
            // Unchanged content that is still reachable uploads nothing and
            // reserves nothing: only a new generation needs a new path.
            final skippable =
                latest != null &&
                latest.digest == prepared.digest &&
                await _canSkipWrite(scope, session, listed, latest);
            if (!skippable) {
              // The reservation this generation is sealed under. The journal
              // holds it once one was made, so a retry seals the same
              // plaintext under the same path instead of reserving another
              // child; the registry names it in the serialized envelope.
              final recorded = state.metadataPath(scope);
              final BackupDerivation reservation;
              if (recorded != null && recorded.digest == prepared.digest) {
                reservation = _reservation(recorded.path);
              } else {
                reservation = _value(
                  await _secrets.reserveMetadataPath(live, group),
                  'secrets.reserve',
                );
                prepared = _value(
                  await _codec.prepare(
                    group,
                    _namingReservation(content, reservation),
                  ),
                  'codec.prepare',
                );
                _admit(live);
                state.setMetadataPath(
                  scope,
                  path: reservation.path,
                  digest: prepared.digest,
                );
              }
              await _create(
                state,
                live,
                scope,
                session,
                listed,
                group,
                prepared,
                reservation,
              );
            }
            _admit(live);
            if (ranDrivePreflight &&
                skippable &&
                state.metadataPath(scope) != null) {
              // The verified copy already has the current content.
              // A reservation left by an abandoned replacement is not a retry.
              state.clearMetadataPath(scope);
            }
            durable = await _prune(state, live, scope, session, listed);
          }
          digest = prepared.digest;
        } on _OperationFailure catch (error) {
          if (write) seen.add(_signature(error, destination));
          failure = error.failure;
          reason = error.reason;
        }
        if (durable == null) {
          try {
            durable = await _provenGenerations(
              scope,
              session,
              listed,
              state.verified(scope),
            );
          } on _OperationFailure catch (error) {
            failure ??= error.failure;
            reason ??= error.reason;
          }
        }
        final latest = durable?.firstOrNull;
        groups.add(
          BackupGroupStatus(
            group: group,
            included: true,
            lastDurableBackup: latest?.verifiedAt,
            previousVersionKept: (durable?.length ?? 0) > 1,
            pendingChanges:
                digest == null ||
                latest?.digest != digest ||
                state.intent(scope) != null,
            skippedCount: skipped,
            excluded: excluded,
            failure: failure,
            actionNeeded: reason,
          ),
        );
      }
      return BackupRunStatus(
        destination: destination,
        groups: List.unmodifiable(groups),
        unsupported: inventory.unsupported,
        unattributedCount: unattributedCount,
        account: selection.account,
        accountName: selection.accountName,
      );
    } on _OperationFailure catch (error) {
      if (write) seen.add(_signature(error, destination));
      return BackupRunStatus(
        destination: destination,
        groups: [
          for (final group in inventory.groups)
            if (selection.groups.contains(group.id))
              BackupGroupStatus(
                group: group,
                included: true,
                // The storage cannot be read, but the journal still knows the
                // last copy that was verified: a failure never erases it.
                lastDurableBackup: _journaled(state, selection, group),
                pendingChanges: true,
                failure: error.failure,
                actionNeeded: error.reason,
              )
            else
              BackupGroupStatus(group: group, included: false),
        ],
        unsupported: inventory.unsupported,
        unattributedCount: 0,
        account: selection.account,
        accountName: selection.accountName,
      );
    } finally {
      authorized?.dispose();
      if (write) _settleFailures(live.view, seen);
    }
  }

  Future<Result<BackupRunStatus, BackupMetadataFailure>> _lockedInspection(
    BackupSessionRef? opened,
    bool write,
    Future<BackupRunStatus> Function(BackupMetadataState, BackupSessionRef)
    action,
  ) => _locked(action, opened: opened, isRun: write);

  /// When the journal last recorded a verified copy of [group], without
  /// touching the storage.
  DateTime? _journaled(
    BackupMetadataState state,
    BackupSelection selection,
    BackupGroup group,
  ) {
    final destination = selection.destination;
    final account = selection.account;
    if (destination == null || account == null) return null;
    return state
        .verified((
          destination: destination,
          account: account,
          group: group.id,
          lineage: selection.lineage,
          generation: selection.generation,
        ))
        .firstOrNull
        ?.verifiedAt;
  }

  Future<void> _reconcile(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupScope scope,
    StorageSession session,
    Map<String, StoredObject> listed,
  ) async {
    final intent = state.intent(scope);
    if (intent == null) return;
    final objectId = intent.objectId;
    final candidates = listed.values.where(
      (object) =>
          object.name == intent.name &&
          (objectId == null || object.id == objectId),
    );
    if (candidates.length > 1) {
      throw const _OperationFailure.unexpected(site: 'reconcile.ambiguous');
    }
    final object = candidates.firstOrNull;
    if (object == null) {
      // A create can finish after its response was lost. Retire this name
      // before retrying, so a late object never aliases a new attempt.
      _admit(live);
      state.discardIntent(scope);
      return;
    }
    final read = await session.read(object, maxBytes: backupMetadataMaxBytes);
    if (read case Err(failure: BackupStorageTooLargeFailure())) {
      // Our own writes never exceed the cap, so the listed bytes are not the
      // ones this intent wrote.
      _admit(live);
      state.discardIntent(scope);
      return;
    }
    final bytes = _storageValue(read);
    if (sha256.convert(bytes).toString() != intent.envelopeDigest) {
      // The bytes were read back in full and differ from what this intent
      // wrote: the mismatch is confirmed, not a transient read failure, which
      // keeps the intent by throwing above. Retire the intent without
      // acknowledging or pruning the damaged object, so this run uploads a
      // fresh generation under a new name instead of reconciling it forever.
      _admit(live);
      state.discardIntent(scope);
      return;
    }
    await _confirm(state, live, scope, session, listed, object, intent);
  }

  Future<void> _create(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupScope scope,
    StorageSession session,
    Map<String, StoredObject> listed,
    BackupGroup group,
    PreparedBackup prepared,
    BackupDerivation reservation,
  ) async {
    final bytes = _value(
      await _secrets.seal(live, group, prepared.plaintext, reservation),
      'secrets.seal',
    );
    if (bytes.length > backupMetadataMaxBytes) {
      throw const _OperationFailure(
        BackupMetadataTooLargeFailure(),
        BackupActionReason.tooLarge,
      );
    }
    // Encryption took time: the session may have ended, or been reopened as a
    // new one, since. The check, the journal write and the start of the
    // upload follow one another without yielding.
    _admit(live);
    final name = '$backupMetadataNamePrefix${randomHex(8)}.bullmeta';
    final BackupIntent intent = (
      name: name,
      digest: prepared.digest,
      envelopeDigest: sha256.convert(bytes).toString(),
      objectId: null,
    );
    state.begin(scope, intent);
    final object = _storageValue(
      await session.create(
        name: name,
        mimeType: backupMetadataMimeType,
        bytes: bytes,
      ),
    );
    // Not admitted again, on purpose: the upload was admitted above and this
    // only records the object it created. Skipping it would leave an object on
    // the destination that the journal never learns it owns.
    state.recordCreated(scope, object.id);
    await _verifyCreated(state, live, scope, session, listed, object, intent);
  }

  /// The record naming a recorded reservation, when only its journaled path
  /// is left. Secrets validates it against its own registry and seals under
  /// the recorded path, never under this description.
  static BackupDerivation _reservation(String path) => BackupDerivation(
    path: path,
    application: 'backup_data',
    status: 'active',
    alias: null,
  );

  /// [content] with [reservation] named in its registry, unless the recorded
  /// registry already holds that path, whose own status and alias then stand.
  static BackupContent _namingReservation(
    BackupContent content,
    BackupDerivation reservation,
  ) => content.derivations.any((record) => record.path == reservation.path)
      ? content
      : BackupContent(
          labels: content.labels,
          wallets: content.wallets,
          derivations: [...content.derivations, reservation],
          silentAccount: content.silentAccount,
          excluded: content.excluded,
        );

  /// Confirms an object this run has just created. A mismatch keeps the
  /// intent: the write's response may still be in flight, and a later run
  /// reconciles it.
  Future<void> _verifyCreated(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupScope scope,
    StorageSession session,
    Map<String, StoredObject> listed,
    StoredObject object,
    BackupIntent intent,
  ) async {
    final Uint8List bytes = _storageValue(
      await session.read(object, maxBytes: backupMetadataMaxBytes),
    );
    if (bytes.length > backupMetadataMaxBytes) {
      throw const _OperationFailure(
        BackupMetadataTooLargeFailure(),
        BackupActionReason.tooLarge,
      );
    }
    // The intent's original ciphertext digest also proves a folder write
    // whose response or durable receipt was lost.
    if (sha256.convert(bytes).toString() != intent.envelopeDigest) {
      throw const _OperationFailure.unexpected(site: 'verify.mismatch');
    }
    await _confirm(state, live, scope, session, listed, object, intent);
  }

  Future<void> _confirm(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupScope scope,
    StorageSession session,
    Map<String, StoredObject> listed,
    StoredObject object,
    BackupIntent intent,
  ) async {
    final refreshed = await _list(session);
    listed
      ..clear()
      ..addAll(refreshed);
    if (!await _hasDurabilityProof(
      scope,
      session,
      listed[object.id],
      intent.envelopeDigest,
      contentVerified: true,
    )) {
      return;
    }

    // An acknowledgement is a journal write: it needs the live session. The
    // intent stays, and a later run reconciles it.
    _admit(live);
    state.acknowledge(
      scope,
      intent,
      objectId: object.id,
      verifiedAt: DateTime.now().toUtc(),
    );
  }

  Future<bool> _canSkipWrite(
    BackupScope scope,
    StorageSession session,
    Map<String, StoredObject> listed,
    BackupGeneration latest,
  ) async {
    return _hasDurabilityProof(
      scope,
      session,
      listed[latest.objectId],
      latest.envelopeDigest,
    );
  }

  Future<bool> _hasDurabilityProof(
    BackupScope scope,
    StorageSession session,
    StoredObject? object,
    String envelopeDigest, {
    bool contentVerified = false,
  }) async {
    if (object == null) return false;
    // A listing only says an object exists under an identifier. Unless the
    // caller just read these exact bytes, the retained generation is read
    // again and compared with the envelope digest the journal recorded.
    if (contentVerified && object.durability == Durability.durable) {
      return true;
    }
    // Only a folder can prove content that its listing does not call durable.
    if (scope.destination != BackupDestination.folder &&
        object.durability != Durability.durable) {
      return false;
    }

    final result = await session.read(object, maxBytes: backupMetadataMaxBytes);
    if (result case Err(
      failure: BackupStorageNotFoundFailure() || BackupStorageTooLargeFailure(),
    )) {
      return false;
    }
    final bytes = _storageValue(result);
    return bytes.length <= backupMetadataMaxBytes &&
        sha256.convert(bytes).toString() == envelopeDigest;
  }

  Future<List<BackupGeneration>> _provenGenerations(
    BackupScope scope,
    StorageSession session,
    Map<String, StoredObject> listed,
    List<BackupGeneration> generations,
  ) async => [
    for (final backup in generations)
      if (await _hasDurabilityProof(
        scope,
        session,
        listed[backup.objectId],
        backup.envelopeDigest,
      ))
        backup,
  ];

  Future<List<BackupGeneration>> _prune(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupScope scope,
    StorageSession session,
    Map<String, StoredObject> listed,
  ) async {
    final generations = state.verified(scope);
    if (generations.length > _retainedGenerations) {
      // Revalidate every candidate against the latest listing before deletion.
      final refreshed = await _list(session);
      listed
        ..clear()
        ..addAll(refreshed);
    }
    final durable = await _provenGenerations(
      scope,
      session,
      listed,
      generations,
    );
    for (final old in durable.skip(_retainedGenerations)) {
      final object = listed[old.objectId];
      if (object == null) continue;
      await _delete(
        state,
        live,
        scope.destination,
        session,
        scope.lineage,
        object,
      );
      listed.remove(old.objectId);
    }
    return durable.take(_retainedGenerations).toList();
  }

  @override
  Future<Result<List<DiscoveredBackup>, BackupMetadataFailure>> discover(
    BackupDestination destination,
  ) async {
    final opened = await _secrets.session();
    if (opened is! Ok<BackupSessionRef, BackupMetadataFailure>) {
      return const Err(BackupMetadataNotReadyFailure());
    }
    // The user may keep the chooser open for minutes: it runs outside the
    // journal guard, and the live session is revalidated inside it.
    final StorageReadSession session;
    try {
      session = await _authorizeForDiscovery(destination);
    } on _OperationFailure catch (error) {
      return Err(error.failure);
    }
    try {
      return await _locked((_, live) async {
        _admit(live);
        return _discover(destination, live, session);
      }, opened: opened.value);
    } finally {
      await session.close();
    }
  }

  Future<List<DiscoveredBackup>> _discover(
    BackupDestination destination,
    BackupSessionRef live,
    StorageReadSession session,
  ) async {
    final inventory = _value(await _inventory.read(), 'inventory.read');
    const maxObjects = 128;
    const maxDownloads = 32;
    const maxTotalBytes = 16 * 1024 * 1024;
    const maxAttempts = 256;
    _admit(live);
    final listing = _storageValue(
      await session.listBounded(
        mimeType: backupMetadataMimeType,
        namePrefix: backupMetadataNamePrefix,
        maxObjects: maxObjects,
      ),
    );
    final objects =
        listing.objects
            .where(
              (object) =>
                  object.name.startsWith(backupMetadataNamePrefix) &&
                  object.name.endsWith('.bullmeta'),
            )
            .toList()
          ..sort(
            (a, b) =>
                ((b.createdAt ?? b.modifiedAt)?.millisecondsSinceEpoch ?? 0)
                    .compareTo(
                      (a.createdAt ?? a.modifiedAt)?.millisecondsSinceEpoch ??
                          0,
                    ),
          );
    final groups = inventory.groups
        .where((group) => !group.isWatchOnly && !group.ambiguous)
        .toList();
    final eligibleParents = groups
        .map((group) => group.secretReference)
        .nonNulls
        .toSet();
    final parents = eligibleParents.take(maxAttempts).toSet();
    final files = <Uint8List>[];
    final downloaded = <StoredObject>[];
    var incomplete =
        listing.truncated || eligibleParents.length > parents.length;
    var reads = 0;
    var remaining = maxTotalBytes;
    for (final object in objects) {
      _admit(live);
      if (parents.isEmpty) break;
      if ((object.size ?? 0) > backupMetadataMaxBytes) continue;
      if (reads >= maxDownloads ||
          (files.length + 1) * parents.length > maxAttempts ||
          remaining <= 0 ||
          (object.size ?? 0) > remaining) {
        incomplete = true;
        break;
      }
      final limit = min(remaining, backupMetadataMaxBytes);
      reads++;
      final read = await session.read(object, maxBytes: limit);
      if (read case Err(failure: BackupStorageNotFoundFailure())) continue;
      if (read case Err(failure: BackupStorageTooLargeFailure())) {
        remaining -= limit;
        if (limit < backupMetadataMaxBytes) incomplete = true;
        continue;
      }
      final bytes = _storageValue(read);
      if (bytes.length > limit) throw const _OperationFailure.unexpected();
      remaining -= bytes.length;
      files.add(bytes);
      downloaded.add(object);
    }
    _admit(live);
    final opened = files.isEmpty
        ? (entries: <OpenedBackup?>[], incomplete: false)
        : _value(await _secrets.open(live, files, parents), 'secrets.open');
    incomplete |= opened.incomplete;
    _admit(live);
    final discovered = <DiscoveredBackup>[];
    BackupMetadataFailure? decodeFailure;
    for (var i = 0; i < opened.entries.length; i++) {
      final authenticated = opened.entries[i];
      if (authenticated == null) continue;
      final object = downloaded[i];
      for (final group in groups.where(
        (group) => group.secretReference == authenticated.parent,
      )) {
        switch (_codec.decode(group, authenticated.plaintext)) {
          case Ok(value: final backup?):
            discovered.add(
              DiscoveredBackup(
                group: group,
                destination: destination,
                storedAt: object.createdAt ?? object.modifiedAt,
                locationName: session.account.displayName,
                content: localizeContent(group, sanitizeContent(backup)),
                scope: live,
                discoveryIncomplete: incomplete,
              ),
            );
          case Ok():
            break;
          case Err(:final failure):
            decodeFailure ??= failure;
        }
      }
    }
    if (discovered.isEmpty && incomplete) {
      throw const _OperationFailure(
        BackupMetadataScanIncompleteFailure(),
        BackupActionReason.unexpected,
      );
    }
    if (discovered.isEmpty && decodeFailure != null) {
      throw _OperationFailure(decodeFailure, BackupActionReason.unexpected);
    }
    _admit(live);
    return List.unmodifiable(discovered);
  }

  @override
  Future<Result<DriveRestoreMatch?, BackupMetadataFailure>> findDriveRestore({
    required String account,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession provisioningSession,
  }) async {
    final opened = await _secrets.session(expected: provisioningSession);
    if (opened case Err(:final failure)) return Err(failure);
    final live = (opened as Ok<BackupSessionRef, BackupMetadataFailure>).value;
    const destination = BackupDestination.googleDrive;
    StorageSession? authorized;
    var retained = false;
    try {
      _admit(live);
      final session = await _authorize(
        destination,
        view: live.view,
        interactive: false,
      );
      authorized = session;
      if (session.account.id != account) {
        throw const _OperationFailure(
          BackupMetadataAccountChangedFailure(),
          BackupActionReason.accountChanged,
        );
      }
      if (session is! AccountBoundStorageSession) {
        throw const _OperationFailure.unexpected(site: 'drive.accountBinding');
      }
      final scope = DriveRestoreScope(live, () => session.isAccountCurrent);
      final result = await _serializeInspection(
        () => _locked(
          (_, _) async => (await _findVaultCopies(
            scope,
            session,
            recoveredParent.hex,
            network,
            destination: destination,
          )).firstOrNull,
          opened: live,
        ),
      );
      _admitDriveRestore(scope);
      retained =
          result is Ok<DriveRestoreMatch?, BackupMetadataFailure> &&
          result.value != null;
      return result;
    } on _OperationFailure catch (error) {
      return Err(error.failure);
    } finally {
      if (!retained) await authorized?.close();
    }
  }

  Future<Result<List<DriveRestoreMatch>, BackupMetadataFailure>>
  findFolderRestoreCopies({
    required FolderSelection folder,
    required Fingerprint recoveredParent,
    required BitcoinNetwork network,
    required BackupSession provisioningSession,
  }) async {
    final opened = await _secrets.session(expected: provisioningSession);
    if (opened case Err(:final failure)) return Err(failure);
    final live = (opened as Ok<BackupSessionRef, BackupMetadataFailure>).value;
    final scope = DriveRestoreScope(live, () => folder.isCurrent);
    return _serializeInspection(
      () => _locked(
        (_, _) => _findVaultCopies(
          scope,
          folder,
          recoveredParent.hex,
          network,
          destination: BackupDestination.folder,
        ),
        opened: live,
      ),
    );
  }

  Future<List<DriveRestoreMatch>> _findVaultCopies(
    DriveRestoreScope scope,
    StorageReadSession session,
    String parent,
    BitcoinNetwork network, {
    required BackupDestination destination,
  }) async {
    final collectAll = destination == BackupDestination.folder;
    const incomplete = _OperationFailure(
      BackupMetadataScanIncompleteFailure(),
      BackupActionReason.unexpected,
    );
    const incompatible = _OperationFailure(
      BackupMetadataIncompatibleFailure(),
      BackupActionReason.unexpected,
    );
    _admitDriveRestore(scope);
    final inventory = _value(await _inventory.read(), 'inventory.read');
    _admitDriveRestore(scope);
    // The fingerprint selects a single candidate in this view. The envelope
    // must still authenticate and match the network and public descriptors.
    final targets = inventory.groups.where(
      (group) => group.secretReference == parent && group.network == network,
    );
    if (targets.length != 1 || !targets.single.eligibleForDefaultBackup) {
      throw incompatible;
    }
    final target = targets.single;
    final listed = await session.listBounded(
      mimeType: backupMetadataMimeType,
      namePrefix: backupMetadataNamePrefix,
      maxObjects: 128,
    );
    _admitDriveRestore(scope);
    if (listed case Err(:final failure)) {
      throw _OperationFailure(
        const BackupMetadataScanIncompleteFailure(),
        BackupActionReason.unexpected,
        storage: failure.runtimeType.toString(),
        site: 'drive.list',
      );
    }
    final listing = (listed as Ok<StorageListing, BackupStorageFailure>).value;
    if (listing.truncated) throw incomplete;
    DateTime? timestamp(StoredObject object) =>
        object.createdAt ?? object.modifiedAt;
    final objects =
        listing.objects
            .where(
              (object) =>
                  object.name.startsWith(backupMetadataNamePrefix) &&
                  object.name.endsWith('.bullmeta'),
            )
            .toList()
          ..sort((a, b) {
            final left = timestamp(a);
            final right = timestamp(b);
            if (left == null) return right == null ? 0 : -1;
            if (right == null) return 1;
            return right.compareTo(left);
          });
    final matches = <DriveRestoreMatch>[];
    var reads = 0;
    var remaining = 16 * 1024 * 1024;
    for (final object in objects) {
      final storedAt = timestamp(object);
      final best = matches.firstOrNull?.backup.storedAt;
      if (!collectAll &&
          best != null &&
          storedAt != null &&
          best.isAfter(storedAt)) {
        break;
      }
      final limit = min(remaining, backupMetadataMaxBytes);
      if (reads >= 32 || limit == 0 || (object.size ?? 0) > limit) {
        // Unread copies matter only if one may be as new as the best match;
        // objects are sorted newest first, so the current one decides.
        final newest = matches.firstOrNull?.backup.storedAt;
        final cannotBeBetter =
            reads >= 32 &&
            newest != null &&
            storedAt != null &&
            newest.isAfter(storedAt);
        if (cannotBeBetter) break;
        throw incomplete;
      }
      reads++;
      _admitDriveRestore(scope);
      final read = await session.read(object, maxBytes: limit);
      _admitDriveRestore(scope);
      if (read is! Ok<Uint8List, BackupStorageFailure>) throw incomplete;
      if (read.value.length > limit) throw incomplete;
      remaining -= read.value.length;
      final opened = _value(
        await _secrets.open(scope.secrets, [read.value], {parent}),
        'secrets.open',
      );
      _admitDriveRestore(scope);
      if (opened.incomplete || opened.entries.length != 1) throw incomplete;
      final authenticated = opened.entries.single;
      if (authenticated == null) continue;
      if (authenticated.parent != parent) throw incompatible;
      final decoded = _value(
        _codec.decode(
          target,
          authenticated.plaintext,
          allowUnmatchedAccounts: true,
        ),
        'codec.decode',
      );
      if (decoded == null) continue;
      final localized = localizeDriveContent(target, sanitizeContent(decoded));
      if (localized.content.wallets.isEmpty) throw incompatible;
      // Null dates and timestamp ties give no priority among matching copies.
      if (!collectAll && matches.isNotEmpty) throw incomplete;
      final writeScope = scope.withWallets(localized.content.wallets, {
        for (final record in localized.content.labels.records)
          if (record.chain == BackupLabelChain.liquid)
            if (record.walletId case final String id) id,
      });
      final digest = collectAll ? sha256.convert(read.value) : null;
      matches.add((
        backup: DiscoveredBackup(
          group: target,
          destination: destination,
          storedAt: storedAt,
          locationName: collectAll ? session.account.displayName : null,
          content: localized.content,
          scope: writeScope,
          unmatchedAccounts: collectAll ? localized.unmatchedAccounts : 0,
          verifySource: digest == null
              ? null
              : () async {
                  if (!writeScope.isCurrent) {
                    return const Err(BackupMetadataScopeChangedFailure());
                  }
                  final current = await session.read(
                    object,
                    maxBytes: backupMetadataMaxBytes,
                  );
                  if (!writeScope.isCurrent) {
                    return const Err(BackupMetadataScopeChangedFailure());
                  }
                  return current.fold(
                    (bytes) => sha256.convert(bytes) == digest
                        ? const Ok(null)
                        : const Err(BackupMetadataStalePlanFailure()),
                    (_) => const Err(BackupMetadataAccessLostFailure()),
                  );
                },
        ),
        scope: writeScope,
        unmatchedAccounts: localized.unmatchedAccounts,
        close: collectAll ? () async {} : session.close,
      ));
    }
    _admitDriveRestore(scope);
    return matches;
  }

  void _admitDriveRestore(DriveRestoreScope scope) {
    if (scope.failure case final failure?) {
      throw _OperationFailure(
        failure,
        failure is BackupMetadataAccountChangedFailure
            ? BackupActionReason.accountChanged
            : BackupActionReason.unexpected,
      );
    }
  }

  @override
  Future<Result<BackupSummary, BackupMetadataFailure>> summary() async {
    if (!File(_store.path).existsSync()) return const Ok(BackupSummary.off);
    return _serializeInspection(
      () => _locked((state, live) async {
        final selection = state.selection;
        _admit(live);
        return BackupSummary(
          enabled: selection.destination != null && selection.groups.isNotEmpty,
          destination: selection.destination,
          accountName: selection.accountName,
          lastDurableBackup: state.lastVerified(selection.lineage),
        );
      }),
    );
  }

  @override
  Future<Result<DriveBackupPlan, BackupMetadataFailure>> inspectDriveBackup(
    String account, {
    BackupSession? provisioningSession,
    BackupDestination destination = BackupDestination.googleDrive,
  }) async {
    BackupSessionRef? opened;
    if (provisioningSession != null) {
      final session = await _secrets.session(expected: provisioningSession);
      if (session case Err(:final failure)) return Err(failure);
      opened = (session as Ok<BackupSessionRef, BackupMetadataFailure>).value;
    }
    return _serializeInspection(
      () => _locked((state, live) async {
        final inventory = _value(await _inventory.read(), 'inventory.read');
        _admit(live);
        final available = Set<String>.unmodifiable(_eligible(inventory));
        final revision = _revision(state.selection);
        // A restore never widens a selection the user already made for this
        // account; only the creation flow expands it, with consent.
        final keeps =
            provisioningSession != null &&
            revision.destination == destination &&
            revision.account == account &&
            revision.groups.isNotEmpty;
        return (
          session: live,
          account: account,
          eligible: keeps
              ? Set<String>.unmodifiable(
                  revision.groups.intersection(available),
                )
              : available,
          available: available,
          revision: revision,
        );
      }, opened: opened),
    );
  }

  @override
  Future<Result<DriveBackupConfiguration, BackupMetadataFailure>>
  configureDriveBackup(DriveBackupPlan plan) => _configureVaultBackup(plan);

  Future<Result<DriveBackupConfiguration, BackupMetadataFailure>>
  configureFolderBackup(DriveBackupPlan plan, FolderSelection folder) =>
      _configureVaultBackup(plan, folder: folder);

  Future<Result<DriveBackupConfiguration, BackupMetadataFailure>>
  _configureVaultBackup(
    DriveBackupPlan plan, {
    FolderSelection? folder,
  }) => _serializeInspection(
    () => _locked((state, live) async {
      _requireRevision(state, plan);
      final previous = plan.revision;
      final destination = folder == null
          ? BackupDestination.googleDrive
          : BackupDestination.folder;
      final expected = (
        destination: destination,
        account: plan.account,
        lineage: previous.lineage,
        generation:
            previous.generation +
            (previous.destination == destination &&
                    previous.account == plan.account
                ? 0
                : 1),
        groups: plan.eligible,
      );
      BackupMetadataFailure? cause;
      String? token;
      try {
        await _driveInventory(plan);
        if (plan.eligible.isEmpty) {
          return (
            configured: null,
            cause: const BackupMetadataIncompatibleFailure(),
            accountConfigured: _selected(state, destination) == plan.account,
          );
        }
        final selection = state.selection;
        if ((folder != null && selection.pendingToken != null) ||
            (selection.pickingUntil?.isAfter(_now()) ?? false)) {
          throw const _OperationFailure(
            BackupMetadataPickInProgressFailure(),
            BackupActionReason.unavailable,
          );
        }
        final StorageSession session;
        try {
          if (folder == null) {
            session = await _authorize(
              destination,
              view: live.view,
              interactive: false,
            );
          } else {
            final storage = _storages[destination];
            if (storage is! FolderBackupStorage ||
                !folder.isCurrent ||
                folder.account.id != plan.account) {
              throw _staleDrivePlan;
            }
            await _settle(state, destination, live.view, strict: true);
            session = _storageValue(
              await storage.stageVaultFolder(folder, scope: live.view),
            );
          }
        } on _OperationFailure catch (error) {
          if (_choosingAgainFixes(error.reason)) throw _accessLost;
          rethrow;
        }
        try {
          if (folder == null && session is! AccountBoundStorageSession) {
            throw const _OperationFailure.unexpected(
              site: 'drive.accountBinding',
            );
          }
          final pick = session.account.pendingPick;
          void admitSelection() {
            final current =
                folder?.isCurrent ??
                (session is AccountBoundStorageSession &&
                    session.isAccountCurrent);
            if (session.account.id != plan.account || !current) {
              throw _staleDrivePlan;
            }
            _requireRevision(state, plan);
          }

          admitSelection();
          // No picker or grant promotion is allowed on this path.
          if (folder == null && pick != null) {
            throw const _OperationFailure.unexpected(site: 'drive.pendingPick');
          }
          final staged = _stage(state, live, destination, session, const {});
          token = staged.token;
          final confirmation = _stageGroups(state, live, staged, plan.eligible);
          await _include(
            state,
            live,
            plan.eligible,
            confirmation,
            beforeConfigure: () async {
              await _driveInventory(plan);
            },
            admitConfigure: admitSelection,
          );
        } finally {
          final pick = session.account.pendingPick;
          session.dispose();
          if (folder != null && pick != null) {
            await _discardPick(destination, live.view, pick: pick);
          }
        }
      } on Exception catch (error) {
        if (error is _OperationFailure &&
            error.failure is BackupMetadataStalePlanFailure) {
          rethrow;
        }
        final failure = _driveFailure(error);
        if (failure == null) rethrow;
        cause = failure;
      } finally {
        if (token != null && state.selection.pendingToken == token) {
          state.clearStaged();
        }
        if (folder != null && token != null) {
          await _settle(state, destination, live.view);
        }
      }
      // _select settles in a finally after its durable write. Classify from
      // the journal, not from whether that call returned normally.
      if (!_matchesRevision(state.selection, expected)) {
        return (
          configured: null,
          cause: cause ?? const BackupMetadataUnexpectedFailure(),
          accountConfigured: _selected(state, destination) == plan.account,
        );
      }
      return (
        configured: (
          session: live,
          account: plan.account,
          eligible: plan.eligible,
          available: plan.available,
          revision: expected,
        ),
        cause: cause,
        accountConfigured: true,
      );
    }, opened: plan.session),
  );

  @override
  Future<Result<DriveBackupCreation, BackupMetadataFailure>> runForDrive(
    DriveBackupPlan configured,
  ) => _serializeInspection(
    () => _locked(
      (state, live) async {
        _requireRevision(state, configured);
        BackupMetadataFailure? cause;
        try {
          final inventory = await _driveInventory(configured);
          final (:status, localOnly: _) = await _inspectStatus(
            state,
            live,
            true,
            capturedInventory: inventory,
          );
          final included = status.groups.where((group) => group.included);
          for (final group in included) {
            cause ??= group.failure;
          }
          final verified = {
            for (final group in included)
              if (group.failure == null &&
                  !group.pendingChanges &&
                  group.lastDurableBackup != null)
                group.group.id,
          };
          if (!_sameGroups(verified, configured.eligible)) {
            cause ??= const BackupMetadataUnexpectedFailure();
          }
          if (cause == null) {
            await _driveInventory(configured);
            _settleAttention(state, live, status, automatic: false);
          }
        } on Exception catch (error) {
          if (error is _OperationFailure &&
              error.failure is BackupMetadataStalePlanFailure) {
            rethrow;
          }
          final failure = _driveFailure(error);
          if (failure == null) rethrow;
          cause = failure;
        }
        // Even an I/O error may leave a valid configured selection. An
        // unreadable journal instead escapes through _locked as indeterminate.
        _requireRevision(state, configured);
        return cause == null
            ? const DriveBackupCopiesVerified()
            : DriveBackupConfiguredForRetry(cause);
      },
      opened: configured.session,
      isRun: true,
    ),
  );

  static const _staleDrivePlan = _OperationFailure(
    BackupMetadataStalePlanFailure(),
    BackupActionReason.unexpected,
  );

  static Set<String> _eligible(BackupInventory inventory) => {
    for (final group in inventory.groups)
      if (group.eligibleForDefaultBackup) group.id,
  };

  static bool _sameGroups(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  static DriveBackupRevision _revision(BackupSelection selection) => (
    destination: selection.destination,
    account: selection.account,
    lineage: selection.lineage,
    generation: selection.generation,
    groups: Set.unmodifiable(selection.groups),
  );

  static bool _matchesRevision(
    BackupSelection selection,
    DriveBackupRevision revision,
  ) =>
      selection.destination == revision.destination &&
      selection.account == revision.account &&
      selection.lineage == revision.lineage &&
      selection.generation == revision.generation &&
      _sameGroups(selection.groups, revision.groups);

  void _requireRevision(BackupMetadataState state, DriveBackupPlan plan) {
    if (!plan.session.isCurrent ||
        !_matchesRevision(state.selection, plan.revision)) {
      throw _staleDrivePlan;
    }
  }

  Future<BackupInventory> _driveInventory(DriveBackupPlan plan) async {
    final result = await _inventory.read();
    if (!plan.session.isCurrent) throw _staleDrivePlan;
    final inventory = _value(result, 'inventory.read');
    if (!_sameGroups(_eligible(inventory), plan.available)) {
      throw _staleDrivePlan;
    }
    return inventory;
  }

  BackupMetadataFailure? _driveFailure(Exception error) {
    if (error is _OperationFailure) {
      _logOperation(error);
      return error.failure;
    }
    if (error is SqliteException ||
        error is FileSystemException ||
        error is FormatException) {
      _logCause(error);
      return const BackupMetadataUnexpectedFailure();
    }
    return null;
  }

  @override
  Future<Result<BackupConfirmation, BackupMetadataFailure>> stage(
    BackupDestination destination,
    Set<String> groups, {
    required bool reselect,
  }) async {
    if (!reselect) {
      // A wallet edit reuses the granted destination and never opens a picker:
      // a grant that was lost or an account that changed is reported, and the
      // user chooses the location again explicitly.
      return _locked((state, live) async {
        await _settle(state, destination, live.view);
        final selection = state.selection;
        if (selection.destination != destination || selection.account == null) {
          throw _accessLost;
        }
        final StorageSession session;
        try {
          session = await _authorize(
            destination,
            view: live.view,
            interactive: false,
          );
        } on _OperationFailure catch (error) {
          // Only a grant that choosing again repairs is a lost access; a
          // transient failure is the user's to retry.
          if (_choosingAgainFixes(error.reason)) throw _accessLost;
          rethrow;
        }
        try {
          if (session.account.id != selection.account) throw _accessLost;
          _admit(live);
          // A wallet-only confirmation promotes nothing. Its staged intent
          // refers to no pick, so reconciling drops whatever an earlier
          // interruption left pending, and nothing else.
          final confirmation = _stage(
            state,
            live,
            destination,
            session,
            groups,
          );
          await _settle(state, destination, live.view);
          return confirmation;
        } finally {
          session.dispose();
        }
      });
    }
    return _afterPick(
      destination,
      (state, live, session) async =>
          _stage(state, live, destination, session, groups),
    );
  }

  static const _accessLost = _OperationFailure(
    BackupMetadataAccessLostFailure(),
    BackupActionReason.permissionRevoked,
  );

  /// The failures a new choice of the destination repairs.
  bool _choosingAgainFixes(BackupActionReason reason) =>
      reason == BackupActionReason.authorizationRequired ||
      reason == BackupActionReason.permissionRevoked;

  BackupConfirmation _stage(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupDestination destination,
    StorageSession session,
    Set<String> groups,
  ) {
    // A wallet-only confirmation reuses the account: keep the name the
    // journal already has when the storage gives none.
    final name =
        session.account.displayName ??
        (state.selection.account == session.account.id
            ? state.selection.accountName
            : null);
    final token = state.stage(
      destination,
      session.account.id,
      groups,
      pick: session.account.pendingPick,
      accountName: name,
    );
    return BackupConfirmation(
      destination: destination,
      account: session.account.id,
      accountName: name,
      pick: session.account.pendingPick,
      generation: state.selection.generation,
      session: live,
      token: token,
      groups: Set.unmodifiable(groups),
    );
  }

  @override
  Future<Result<BackupConfirmation, BackupMetadataFailure>> stageGroups(
    BackupConfirmation authorized,
    Set<String> groups,
  ) => _locked((state, live) async {
    try {
      return _stageGroups(state, live, authorized, groups);
    } on _OperationFailure {
      final pick = authorized.pick;
      if (pick != null) {
        await _discardPick(authorized.destination, live.view, pick: pick);
      }
      rethrow;
    }
  });

  BackupConfirmation _stageGroups(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupConfirmation authorized,
    Set<String> groups,
  ) {
    final selection = state.selection;
    final stale =
        !authorized.session.isCurrent ||
        authorized.session.view != live.view ||
        selection.pendingDestination != authorized.destination ||
        selection.pendingAccount != authorized.account ||
        selection.pendingToken != authorized.token ||
        selection.generation != authorized.generation;
    if (stale || !state.stageGroups(authorized.token, groups)) {
      throw const _OperationFailure(
        BackupMetadataScopeChangedFailure(),
        BackupActionReason.unexpected,
      );
    }
    return BackupConfirmation(
      destination: authorized.destination,
      account: authorized.account,
      accountName: authorized.accountName,
      pick: authorized.pick,
      generation: authorized.generation,
      session: authorized.session,
      token: authorized.token,
      groups: Set.unmodifiable(groups),
    );
  }

  @override
  Future<Result<void, BackupMetadataFailure>> discardStaged(
    BackupConfirmation confirmation,
  ) => _locked((state, live) async {
    _admit(live);
    // Only the intent this confirmation staged: declining one that was
    // replaced, or shown in another view, leaves the newer intent alone.
    if (confirmation.session.view != live.view ||
        state.selection.pendingToken != confirmation.token) {
      return;
    }
    state.clearStaged();
    // The declined pick never replaces the folder that works. A confirmation
    // that reused the grant has no pick, and nothing is dropped.
    final pick = confirmation.pick;
    if (pick != null) {
      await _discardPick(confirmation.destination, live.view, pick: pick);
    }
  });

  @override
  Future<Result<void, BackupMetadataFailure>> include(
    Set<String> groups,
    BackupConfirmation confirmation,
  ) => _locked((state, live) => _include(state, live, groups, confirmation));

  Future<void> _include(
    BackupMetadataState state,
    BackupSessionRef live,
    Set<String> groups,
    BackupConfirmation confirmation, {
    Future<void> Function()? beforeConfigure,
    void Function()? admitConfigure,
  }) async {
    final selection = state.selection;
    // One conditional write of exactly what was shown: the destination and
    // account that were granted, the generation they replace, the session.
    final stale =
        !confirmation.session.isCurrent ||
        confirmation.session.view != live.view ||
        selection.pendingDestination != confirmation.destination ||
        selection.pendingAccount != confirmation.account ||
        selection.pendingToken != confirmation.token ||
        selection.generation != confirmation.generation;
    if (stale) {
      // This confirmation is dead: its own pick, if it made one, goes with it.
      final pick = confirmation.pick;
      if (pick != null) {
        await _discardPick(confirmation.destination, live.view, pick: pick);
      }
    }
    if (stale ||
        selection.pendingGroups.length != groups.length ||
        !selection.pendingGroups.containsAll(groups) ||
        groups.length != confirmation.groups.length ||
        !confirmation.groups.containsAll(groups)) {
      throw const _OperationFailure(
        BackupMetadataScopeChangedFailure(),
        BackupActionReason.unexpected,
      );
    }
    await _select(
      state,
      live,
      confirmation.destination,
      pick: confirmation.pick,
      account: confirmation.account,
      accountName: confirmation.accountName,
      groups: groups,
      beforeConfigure: beforeConfigure,
      admitConfigure: admitConfigure,
    );
  }

  /// Records the selection in the journal, then settles the grant: the
  /// journal is committed before the previous grant is released, so an
  /// interruption at any point leaves the journal and a grant that agree.
  Future<void> _select(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupDestination destination, {
    required String? pick,
    required String account,
    String? accountName,
    required Set<String> groups,
    Future<void> Function()? beforeConfigure,
    void Function()? admitConfigure,
  }) async {
    try {
      _admit(live);
    } on _OperationFailure {
      if (pick != null) {
        await _discardPick(destination, live.view, pick: pick);
      }
      rethrow;
    }
    final strict = beforeConfigure != null;
    await _settle(state, destination, live.view, strict: strict);
    if (pick != null) {
      final storage = _storages[destination];
      if (storage == null) throw const _OperationFailure.unexpected();
      _storageValue(
        await storage.commitAuthorization(scope: live.view, pick: pick),
      );
    }
    if (beforeConfigure != null) await beforeConfigure();
    try {
      _admit(live);
      admitConfigure?.call();
      state.configure(
        destination: destination,
        account: account,
        accountName: accountName,
        groups: groups,
      );
    } finally {
      // Whichever way the journal write ended, the grant follows it.
      await _settle(state, destination, live.view, strict: strict);
    }
  }

  String? _selected(BackupMetadataState state, BackupDestination destination) {
    final selection = state.selection;
    return selection.destination == destination ? selection.account : null;
  }

  @override
  Future<Result<void, BackupMetadataFailure>> configure({
    required BackupDestination? destination,
    required Set<String> groups,
    required bool deleteOwnedFiles,
  }) {
    if (destination != null) {
      return _afterPick(destination, (state, live, session) async {
        if (groups.isEmpty) {
          // Nothing is chosen: granted, not on.
          state.stage(destination, session.account.id, const {});
          return;
        }
        await _select(
          state,
          live,
          destination,
          pick: session.account.pendingPick,
          account: session.account.id,
          accountName: session.account.displayName,
          groups: groups,
        );
      });
    }
    return _locked((state, live) async {
      final previous = state.selection;
      final previousDestination = previous.destination;
      if (deleteOwnedFiles && previousDestination != null) {
        final session = await _authorize(
          previousDestination,
          view: live.view,
          interactive: false,
        );
        try {
          if (session.account.id != previous.account) {
            throw const _OperationFailure.unexpected();
          }
          final owned = state.owned(
            previousDestination,
            session.account.id,
            previous.lineage,
          );
          final listed = await _list(session);
          for (final id in owned) {
            final object = listed[id];
            if (object != null) {
              await _delete(
                state,
                live,
                previousDestination,
                session,
                previous.lineage,
                object,
              );
            }
          }
        } finally {
          session.dispose();
        }
      }
      _admit(live);
      state.configure(destination: null, account: null, groups: groups);
    });
  }

  /// Lets the user choose a location outside the journal guard, which a
  /// chooser would otherwise hold for minutes, then revalidates the live
  /// session inside it. A failure drops the pick, so the folder that works is
  /// never replaced by one nobody confirmed.
  Future<Result<T, BackupMetadataFailure>> _afterPick<T>(
    BackupDestination destination,
    Future<T> Function(
      BackupMetadataState state,
      BackupSessionRef live,
      StorageSession session,
    )
    action,
  ) async {
    final opened = await _secrets.session();
    if (opened is! Ok<BackupSessionRef, BackupMetadataFailure>) {
      return const Err(BackupMetadataNotReadyFailure());
    }
    final live = opened.value;
    // Recorded in the journal before the picker opens: another engine on this
    // journal then leaves the pick alone while it is not yet staged.
    // The mark is taken conditionally, under the journal guard: another
    // engine's current mark is never overwritten, since that would let a
    // status read reconcile its unstaged pick away.
    final marked = await _locked((state, live) async {
      final mark = state.selection;
      final until = mark.pickingUntil;
      if (mark.pickingBy != null &&
          mark.pickingBy != _engine &&
          until != null &&
          until.isAfter(_now())) {
        throw const _OperationFailure(
          BackupMetadataPickInProgressFailure(),
          BackupActionReason.unavailable,
        );
      }
      state.markPicking(destination, _engine, _now().add(_pickingWindow));
    }, opened: live);
    if (marked case Err(:final failure)) return Err(failure);
    final StorageSession session;
    try {
      session = await _authorize(
        destination,
        view: live.view,
        interactive: true,
      );
    } on _OperationFailure catch (error) {
      await _clearPicking(live);
      return Err(error.failure);
    }
    final pick = session.account.pendingPick;
    if (pick != null) _inFlight.add(pick);
    try {
      final result = await _locked((state, live) async {
        // The chooser may have taken time: the session may have ended.
        _admit(live);
        // Our mark kept every other engine from reconciling the pick away. If
        // it expired meanwhile (a suspension, a clock jump) or was replaced,
        // the pick may be gone: fail so the user picks again, never hand back
        // a confirmation that cannot succeed.
        final mark = state.selection;
        final until = mark.pickingUntil;
        if (pick != null &&
            (mark.pickingBy != _engine ||
                until == null ||
                !until.isAfter(_now()))) {
          throw const _OperationFailure(
            BackupMetadataScopeChangedFailure(),
            BackupActionReason.unexpected,
          );
        }
        // The pick itself must still be pending: a reconcile that ran while
        // the picker was open (this engine's mark could not stop one with a
        // skewed clock) would have dropped it, and a confirmation of a pick
        // that is gone can never succeed.
        if (pick != null) {
          final stillPending = _storageValue(
            await _storages[destination]?.isAuthorizationPending(
                  scope: live.view,
                  pick: pick,
                ) ??
                const Ok(false),
          );
          if (!stillPending) {
            throw const _OperationFailure(
              BackupMetadataScopeChangedFailure(),
              BackupActionReason.unexpected,
            );
          }
        }
        await _settle(state, destination, live.view);
        return action(state, live, session);
      }, opened: live);
      if (result is Err && pick != null) {
        await _discardPick(destination, live.view, pick: pick);
      }
      return result;
    } finally {
      if (pick != null) _inFlight.remove(pick);
      session.dispose();
      await _clearPicking(live);
    }
  }

  /// Best effort: the mark expires by itself, so a failure here only delays
  /// another engine's reconcile.
  Future<void> _clearPicking(BackupSessionRef live) async {
    try {
      await _locked(
        (state, live) async => state.clearPicking(_engine),
        opened: live,
      );
    } on Exception {
      // Left to expire.
    }
  }

  /// Best effort: drops the pick the user did not confirm. It names the pick:
  /// another one, made since, is never dropped by mistake.
  Future<void> _discardPick(
    BackupDestination destination,
    String view, {
    required String pick,
  }) async {
    final storage = _storages[destination];
    if (storage == null) return;
    await storage.discardAuthorization(scope: view, pick: pick).then((_) {});
  }

  /// Best effort: settles what an interruption left for [destination] against
  /// what the journal says: the account it selects, and the picks its staged
  /// intent (or a pick in flight) still refers to. Anything else pending can
  /// no longer be confirmed.
  Future<void> _settle(
    BackupMetadataState state,
    BackupDestination destination,
    String view, {
    bool strict = false,
  }) async {
    final storage = _storages[destination];
    if (storage == null) return;
    final selection = state.selection;
    // Another engine is letting the user choose this location: the pick it
    // records is not in the journal yet, so nothing is reconciled until its
    // mark is cleared or expires.
    final until = selection.pickingUntil;
    if (selection.pickingDestination == destination &&
        selection.pickingBy != _engine &&
        until != null &&
        until.isAfter(_now())) {
      return;
    }
    final staged = selection.pendingDestination == destination
        ? selection.pendingPick
        : null;
    final result = await storage.reconcileAuthorization(
      scope: view,
      selectedAccount: _selected(state, destination),
      keepPicks: {?staged, ..._inFlight},
    );
    if (strict) _storageValue(result);
  }

  Future<void> _settleAll(BackupMetadataState state, String view) async {
    for (final destination in _storages.keys) {
      await _settle(state, destination, view);
    }
  }

  Future<void> _delete(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupDestination destination,
    StorageSession session,
    String lineage,
    StoredObject object,
  ) async {
    _admit(live);
    final result = await session.delete(object);
    if (result case Err(:final failure)
        when failure is! BackupStorageNotFoundFailure) {
      _storageValue(result);
    }
    // Not admitted again, on purpose: the deletion was admitted just above and
    // this forgets the object it removed. Keeping the entry would make a later
    // run delete a name that is already gone.
    state.forget(destination, session.account.id, lineage, object.id);
  }

  Future<StorageSession> _authorize(
    BackupDestination destination, {
    required String view,
    required bool interactive,
  }) async {
    final storage = _storages[destination];
    if (storage == null) throw const _OperationFailure.unexpected();
    return _storageValue(
      await storage.authorize(interactive: interactive, scope: view),
    );
  }

  /// Reads a destination without touching the configured grant: browsing for
  /// a restore file never changes where scheduled backups are written.
  Future<StorageReadSession> _authorizeForDiscovery(
    BackupDestination destination,
  ) async {
    final storage = _storages[destination];
    if (storage == null) throw const _OperationFailure.unexpected();
    return _storageValue(await storage.authorizeForDiscovery());
  }

  Future<Map<String, StoredObject>> _list(StorageReadSession session) async {
    final objects = _storageValue(
      await session.list(
        mimeType: backupMetadataMimeType,
        namePrefix: backupMetadataNamePrefix,
      ),
    );
    return {
      for (final object in objects)
        if (object.name.startsWith(backupMetadataNamePrefix) &&
            object.name.endsWith('.bullmeta'))
          object.id: object,
    };
  }

  /// Revokes an operation whose session ended, before an effect starts. It is
  /// synchronous: the check and the effect's first step cannot be separated by
  /// a lock.
  void _admit(BackupSessionRef live) {
    if (!live.isCurrent) {
      throw const _OperationFailure(
        BackupMetadataScopeChangedFailure(),
        BackupActionReason.unexpected,
      );
    }
  }

  Future<Result<T, BackupMetadataFailure>> _locked<T>(
    Future<T> Function(BackupMetadataState, BackupSessionRef live) action, {
    BackupSessionRef? opened,
    bool isRun = false,
  }) async {
    final BackupSessionRef live;
    if (opened != null) {
      live = opened;
    } else {
      final session = await _secrets.session();
      if (session is! Ok<BackupSessionRef, BackupMetadataFailure>) {
        return const Err(BackupMetadataNotReadyFailure());
      }
      live = session.value;
    }
    try {
      final result = await _store.locked(
        (state) => action(state, live),
        view: live.view,
      );
      if (isRun) _busyViews.remove(live.view);
      return Ok(result);
    } on BackupMetadataGuardBusy {
      if (isRun && _busyViews.add(live.view)) {
        log.warning('backup_metadata.run.busy');
      }
      return const Err(BackupMetadataBusyFailure());
    } on _OperationFailure catch (error) {
      if (isRun) _busyViews.remove(live.view);
      _logOperation(error);
      return Err(error.failure);
    } on BackupMetadataStoreNotReady {
      if (isRun) _busyViews.remove(live.view);
      return const Err(BackupMetadataNotReadyFailure());
    } on SqliteException catch (error) {
      if (isRun) _busyViews.remove(live.view);
      _logCause(error);
      return const Err(BackupMetadataUnexpectedFailure());
    } on FileSystemException catch (error) {
      if (isRun) _busyViews.remove(live.view);
      _logCause(error);
      return const Err(BackupMetadataUnexpectedFailure());
    } on FormatException catch (error) {
      if (isRun) _busyViews.remove(live.view);
      _logCause(error);
      return const Err(BackupMetadataUnexpectedFailure());
    }
  }

  /// Fixed label and types only: the failure's and the storage's type, the
  /// reason and the destination's name. Never a file name, URI, account,
  /// digest or label.
  String _signature(_OperationFailure error, BackupDestination destination) =>
      'backup_metadata.run.failed failure=${error.failure.runtimeType}'
      ' reason=${error.reason.name} destination=${destination.name}'
      '${error.site == null ? '' : ' site=${error.site}'}'
      '${error.storage == null ? '' : ' storage=${error.storage}'}';

  /// Logs a failure on the transition into it and the recovery from it, never
  /// each repetition of an automatic run.
  void _settleFailures(String view, Set<String> seen) {
    final before = _failing[view] ?? const <String>{};
    for (final signature in seen.difference(before)) {
      log.warning(signature);
    }
    if (seen.isEmpty) {
      if (before.isNotEmpty) log.fine('backup_metadata.run.recovered');
      _failing.remove(view);
    } else {
      _failing[view] = seen;
    }
  }

  /// A completed write run either rearmed the announcement latch (every
  /// included wallet was saved) or, for an automatic run, claimed it once for
  /// one incident. A manual failure never announces, and a run with no
  /// destination or nothing selected changes nothing.
  void _settleAttention(
    BackupMetadataState state,
    BackupSessionRef live,
    BackupRunStatus status, {
    required bool automatic,
    void Function(BackupSessionRef live)? onClaimed,
  }) {
    final included = status.groups.where((group) => group.included).toList();
    if (status.destination == null || included.isEmpty) return;
    if (!included.any((group) => group.failure != null)) {
      // Every selected wallet of the view was saved and proven durable. A
      // selected group the inventory no longer lists is not a success, so the
      // latch stays until a run accounts for it.
      final selected = state.selection.groups;
      final saved =
          included.every((group) => !group.pendingChanges) &&
          included.length == selected.length;
      if (saved) {
        // The session may have ended while the run settled its journals: a
        // stale one must not rearm the latch any more than claim it.
        _admit(live);
        state.clearAttention();
      }
      return;
    }
    if (!automatic) return;
    // The session may have ended while the run settled its journals: the latch
    // is only written for a live one.
    _admit(live);
    if (state.claimAttention()) onClaimed?.call(live);
  }

  /// Announces a claimed incident outside the journal guard. The durable
  /// transition is already committed: a failed alert never changes the run's
  /// result, and nothing of the platform's answer reaches the logs.
  Future<void> _announceAttention(BackupSessionRef live) async {
    log.warning('backup_metadata.run.attention');
    final attention = _attention;
    if (attention == null || !live.isCurrent) return;
    try {
      await attention.announce(live);
    } on Exception {
      // Best effort: an alert that cannot be shown never fails the backup.
      log.warning('backup_metadata.alert.failed');
    }
  }

  void _logOperation(_OperationFailure error) => log.warning(
    'backup_metadata.operation.failed failure=${error.failure.runtimeType}'
    ' reason=${error.reason.name}'
    '${error.site == null ? '' : ' site=${error.site}'}'
    '${error.storage == null ? '' : ' storage=${error.storage}'}',
  );

  /// The type of an unexpected exception, and a SQLite result code: never
  /// its message, which may carry a path or a statement.
  void _logCause(Object error) => log.warning(
    'backup_metadata.operation.failed site=guard cause=${error.runtimeType}'
    '${error is SqliteException ? ' code=${error.resultCode}' : ''}',
  );

  T _value<T>(Result<T, BackupMetadataFailure> result, String site) =>
      switch (result) {
        Ok(:final value) => value,
        Err(:final failure) => throw _OperationFailure(
          failure,
          failure is BackupMetadataTooLargeFailure
              ? BackupActionReason.tooLarge
              : BackupActionReason.unexpected,
          site: site,
        ),
      };

  T _storageValue<T>(Result<T, BackupStorageFailure> result) =>
      switch (result) {
        Ok(:final value) => value,
        Err(:final failure) => throw _storageFailure(
          failure,
        ).withStorage(failure.runtimeType.toString()),
      };

  _OperationFailure _storageFailure(BackupStorageFailure failure) =>
      switch (failure) {
        BackupStorageTooLargeFailure() => const _OperationFailure(
          BackupMetadataTooLargeFailure(),
          BackupActionReason.tooLarge,
        ),
        BackupStorageAuthorizationRequiredFailure() =>
          const _OperationFailure.unexpected(
            reason: BackupActionReason.authorizationRequired,
          ),
        BackupStorageCancelledFailure() => const _OperationFailure(
          BackupMetadataCancelledFailure(),
          BackupActionReason.cancelled,
        ),
        BackupStoragePermissionRevokedFailure() =>
          const _OperationFailure.unexpected(
            reason: BackupActionReason.permissionRevoked,
          ),
        BackupStorageQuotaExceededFailure() =>
          const _OperationFailure.unexpected(
            reason: BackupActionReason.quotaExceeded,
          ),
        BackupStorageUnavailableFailure() => const _OperationFailure.unexpected(
          reason: BackupActionReason.unavailable,
        ),
        BackupStorageNotFoundFailure() ||
        BackupStorageUnexpectedFailure() ||
        BackupStoragePromotionRefusedFailure() =>
          const _OperationFailure.unexpected(),
      };
}

typedef _CaptureCounts = ({int unattributed, int skipped, int excluded});

sealed class _GroupCapture {
  final _CaptureCounts counts;

  const _GroupCapture(this.counts);
}

final class _PreparedGroup extends _GroupCapture {
  final BackupContent content;
  final PreparedBackup backup;

  const _PreparedGroup(super.counts, this.content, this.backup);
}

final class _FailedCapture extends _GroupCapture {
  final Exception error;
  final StackTrace stackTrace;

  const _FailedCapture(super.counts, this.error, this.stackTrace);
}

final class _OperationFailure implements Exception {
  final BackupMetadataFailure failure;
  final BackupActionReason reason;

  /// The type of the storage failure behind this one, for the support log.
  final String? storage;

  /// A fixed label naming where it was raised, for the support log.
  final String? site;

  const _OperationFailure(this.failure, this.reason, {this.storage, this.site});

  const _OperationFailure.unexpected({
    this.reason = BackupActionReason.unexpected,
    this.site,
  }) : failure = const BackupMetadataUnexpectedFailure(),
       storage = null;

  _OperationFailure withStorage(String type) =>
      _OperationFailure(failure, reason, storage: type, site: 'storage');
}
