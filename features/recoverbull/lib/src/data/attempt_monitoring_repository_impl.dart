import 'dart:async';
import 'dart:math' show max;

import 'package:bull_logger/bull_logger.dart';
import 'package:convert/convert.dart' show hex;
import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart';
import 'package:primitives/primitives.dart';

import '../domain/entities/attempt_observation.dart';
import '../domain/entities/backup_monitoring.dart';
import '../domain/entities/backup_settings.dart';
import '../domain/entities/encrypted_vault.dart';
import '../domain/recoverbull_failure.dart';
import '../domain/recoverbull_server_url.dart';
import '../domain/repositories/attempt_monitoring_repository.dart';
import 'database/recoverbull_database.dart';
import 'recoverbull_storage_failure.dart';

/// Own credits are cumulative since the window anchor, never re-used by a poll.
/// Unresolved operations survive process death and deliberately reduce coverage.
final class AttemptMonitoringRepositoryImpl
    implements AttemptMonitoringRepository {
  final RecoverBullDatabase _database;
  final bool _durable;
  final RecoverBullFailure? _unavailableFailure;
  final Future<Result<BackupSettings, RecoverBullFailure>> Function()?
  _readLiveSettings;

  /// Fires when the active endpoint may have changed without an owner write.
  final Stream<void>? _endpointChanges;

  AttemptMonitoringRepositoryImpl(
    this._database, {
    required this._durable,
    this._unavailableFailure,
    this._readLiveSettings,
    Stream<void>? endpointChanges,
    // ignore: prefer_initializing_formals
  }) : _endpointChanges = endpointChanges;

  Uint8List _digest(EncryptedVault vault) =>
      Uint8List.fromList(sha256.convert(hex.decode(vault.id)).bytes);
  Future<RecoverbullStateData> _state() =>
      _database.select(_database.recoverbullState).getSingle();

  Future<Result<BackupSettings, RecoverBullFailure>> _settings(
    RecoverbullStateData state,
  ) async {
    final readLive = _readLiveSettings;
    if (readLive != null) return readLive();
    final server = Uri.tryParse(state.server);
    if (server == null || !isValidRecoverBullServerUrl(server)) {
      return const Err(VaultStorageFailure());
    }
    return Ok(
      BackupSettings(
        server: server,
        permissionGranted: state.permissionGranted,
        monitoringEnabled: state.monitoringEnabled,
        generation: state.generation,
      ),
    );
  }

  bool _current(BackupSettings current, BackupSettings expected) =>
      current.server == expected.server && current.sameGeneration(expected);

  Future<void> _revision() => _database.customStatement(
    'UPDATE recoverbull_state SET monitoring_revision = monitoring_revision + 1',
  );

  Future<void> _enroll(String server, Uint8List digest) async {
    await _database
        .into(_database.recoverbullMonitoredVaults)
        .insert(
          RecoverbullMonitoredVaultsCompanion.insert(
            server: server,
            digest: digest,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  @override
  Future<Result<void, RecoverBullFailure>> register(
    BackupSettings settings,
    EncryptedVault vault,
  ) => _guard(() async {
    if (!_durable) {
      return Err(_unavailableFailure ?? const RecoverBullJournalFailure());
    }
    final current = await _settings(await _state());
    if (current case Err(:final failure)) return Err(failure);
    if (current case Ok(:final value) when !_current(value, settings)) {
      return const Err(VaultContextChangedFailure());
    }
    await _enroll(settings.server.toString(), _digest(vault));
    await _revision();
    return const Ok(null);
  });

  @override
  Future<Result<OwnBackupOperation, RecoverBullFailure>> begin(
    BackupSettings settings,
    EncryptedVault vault,
  ) => _guard(() async {
    // This is mandatory even with monitoring opted out. A memory database
    // cannot durably establish that the following network request is ours.
    if (!_durable) {
      return Err(_unavailableFailure ?? const RecoverBullJournalFailure());
    }
    final current = await _settings(await _state());
    if (current case Err(:final failure)) return Err(failure);
    if (current case Ok(:final value)
        when !value.permissionGranted || !_current(value, settings)) {
      return const Err(VaultContextChangedFailure());
    }
    final server = settings.server.toString();
    final digest = _digest(vault);
    await _enroll(server, digest);
    final id = await _database
        .into(_database.recoverbullOwnOperations)
        .insert(
          RecoverbullOwnOperationsCompanion.insert(
            server: server,
            digest: digest,
          ),
        );
    await _database.customStatement(
      'UPDATE recoverbull_monitored_vaults SET own_requests = own_requests + 1, unknown = 1 WHERE server = ? AND digest = ?',
      [server, digest],
    );
    await _revision();
    return Ok(OwnBackupOperation(id, settings));
  });

  Future<int> _pending(String server, Uint8List digest) async =>
      (await _database
              .customSelect(
                'SELECT count(*) AS n FROM recoverbull_own_operations WHERE server = ? AND digest = ?',
                variables: [Variable(server), Variable(digest)],
              )
              .getSingle())
          .read<int>('n');

  @override
  Future<Result<void, RecoverBullFailure>> complete(
    OwnBackupOperation operation, {
    AttemptObservation? observation,
    bool lockout = false,
    bool trashed = false,
  }) => _guard(() async {
    final pending = await (_database.select(
      _database.recoverbullOwnOperations,
    )..where((row) => row.id.equals(operation.id))).getSingleOrNull();
    if (pending == null) return const Ok(null);
    final state = await _state();
    final current = await _settings(state);
    if (current case Err(:final failure)) return Err(failure);
    // Revocation invalidates completion but preserves the sent-operation marker.
    if (current case Ok(:final value)
        when !value.permissionGranted || !_current(value, operation.settings)) {
      return const Ok(null);
    }
    final row =
        await (_database.select(_database.recoverbullMonitoredVaults)..where(
              (row) =>
                  row.server.equals(pending.server) &
                  row.digest.equals(pending.digest),
            ))
            .getSingle();
    if (trashed) {
      await (_database.delete(_database.recoverbullMonitoredVaults)..where(
            (row) =>
                row.server.equals(pending.server) &
                row.digest.equals(pending.digest),
          ))
          .go();
      await (_database.delete(_database.recoverbullAlerts)..where(
            (row) =>
                row.server.equals(pending.server) &
                row.digest.equals(pending.digest),
          ))
          .go();
      await (_database.delete(_database.recoverbullOwnOperations)..where(
            (row) =>
                row.server.equals(pending.server) &
                row.digest.equals(pending.digest),
          ))
          .go();
    } else {
      if (lockout && state.monitoringEnabled) {
        await _alert(row, row.window ?? 0, BackupAlertKind.lockout);
      }
      if (observation != null) {
        await _apply(
          row,
          observation,
          null,
          enabled: state.monitoringEnabled,
          completing: true,
        );
        await (_database.delete(
          _database.recoverbullOwnOperations,
        )..where((row) => row.id.equals(operation.id))).go();
      }
      // A missing response/status, including a timeout, does not prove that the
      // server will not count this request later. Its credit never expires.
    }
    await _revision();
    return const Ok(null);
  });

  @override
  Future<Result<MonitoringCheck?, RecoverBullFailure>> prepare() =>
      _guard(() async {
        final state = await _state();
        final current = await _settings(state);
        if (current case Err(:final failure)) return Err(failure);
        final settings =
            (current as Ok<BackupSettings, RecoverBullFailure>).value;
        if (!_durable ||
            !settings.permissionGranted ||
            !settings.monitoringEnabled) {
          return const Ok(null);
        }
        final rows = await (_database.select(
          _database.recoverbullMonitoredVaults,
        )..where((row) => row.server.equals(settings.server.toString()))).get();
        if (rows.isEmpty) return const Ok(null);
        return Ok(
          MonitoringCheck(
            settings,
            state.monitoringRevision,
            rows.map((row) => hex.encode(row.digest)).toSet(),
          ),
        );
      });

  @override
  Future<Result<void, RecoverBullFailure>> observe(
    MonitoringCheck check,
    AttemptSnapshot? snapshot,
  ) => _guard(() async {
    final state = await _state();
    final current = await _settings(state);
    if (current case Err(:final failure)) return Err(failure);
    final settings = (current as Ok<BackupSettings, RecoverBullFailure>).value;
    if (!_current(settings, check.settings) ||
        !settings.permissionGranted ||
        !settings.monitoringEnabled ||
        state.monitoringRevision != check.revision) {
      return const Ok(null);
    }
    final rows = await (_database.select(
      _database.recoverbullMonitoredVaults,
    )..where((row) => row.server.equals(settings.server.toString()))).get();
    for (final row in rows) {
      final sample = snapshot?.entries[hex.encode(row.digest)];
      if (snapshot != null && sample == null && row.anchorRequests == null) {
        // A published snapshot without this vault proves nobody asked for it
        // yet, so every request it shows later is new.
        final pending = await _pending(row.server, row.digest);
        await _write(
          row,
          RecoverbullMonitoredVaultsCompanion(
            anchorRequests: const Value(0),
            observedRequests: const Value(0),
            collection: Value(
              snapshot.collectionStartedAt.millisecondsSinceEpoch,
            ),
            ownRequests: Value(pending),
            unknown: Value(pending > 0),
          ),
        );
      } else if (sample == null) {
        await _write(
          row,
          const RecoverbullMonitoredVaultsCompanion(unknown: Value(true)),
        );
      } else {
        await _apply(
          row,
          sample,
          snapshot?.collectionStartedAt.millisecondsSinceEpoch,
          enabled: true,
        );
      }
    }
    await _revision();
    return const Ok(null);
  });

  Future<void> _apply(
    RecoverbullMonitoredVault row,
    AttemptObservation sample,
    int? collection, {
    required bool enabled,
    bool completing = false,
  }) async {
    final window = sample.publicWindow;
    final exact = completing
        ? sample.windowStartedAt.millisecondsSinceEpoch
        : null;
    final anchor = row.anchorRequests;
    final previousWindow = row.window;
    final previousExact = row.exactWindow;
    final previousCollection = row.collection;
    final pending = await _pending(row.server, row.digest);
    // Cached snapshots may precede an inline status; never move backwards.
    if ((exact != null && previousExact != null && exact < previousExact) ||
        (previousWindow != null && window < previousWindow) ||
        (collection != null &&
            previousCollection != null &&
            collection < previousCollection)) {
      return;
    }
    // Anchored at zero before the vault had any window: its first window is new.
    final fromZero = anchor == 0 && previousWindow == null;
    final discontinuity =
        anchor == null ||
        (window != previousWindow && !fromZero) ||
        (exact != null && previousExact != null && exact != previousExact) ||
        (collection != null &&
            previousCollection != null &&
            collection != previousCollection);
    if (discontinuity) {
      // A later window or collection began after we last saw this vault, so
      // all its requests are new: only our own not yet seen can explain them.
      if (enabled && anchor != null) {
        final seen = (row.observedRequests ?? anchor) - anchor;
        if (sample.requests > max(0, row.ownRequests - seen)) {
          await _alert(row, window, BackupAlertKind.unexplainedActivity);
        }
      }
      await _write(
        row,
        RecoverbullMonitoredVaultsCompanion(
          anchorRequests: Value(sample.requests),
          observedRequests: Value(sample.requests),
          window: Value(window),
          exactWindow: Value(exact),
          collection: collection == null
              ? const Value.absent()
              : Value(collection),
          // The completing request is already included in this new anchor.
          ownRequests: Value(pending - (completing ? 1 : 0)),
          unknown: const Value(true),
        ),
      );
      return;
    }
    final highest = row.observedRequests;
    if (highest != null && sample.requests < highest) {
      await _write(
        row,
        const RecoverbullMonitoredVaultsCompanion(unknown: Value(true)),
      );
      return;
    }
    if (enabled && sample.requests - anchor > row.ownRequests) {
      await _alert(row, window, BackupAlertKind.unexplainedActivity);
    }
    await _write(
      row,
      RecoverbullMonitoredVaultsCompanion(
        observedRequests: Value(sample.requests),
        window: Value(window),
        exactWindow: exact == null ? const Value.absent() : Value(exact),
        collection: collection == null
            ? const Value.absent()
            : Value(collection),
        unknown: Value(pending > (completing ? 1 : 0)),
      ),
    );
  }

  Future<void> _write(
    RecoverbullMonitoredVault row,
    RecoverbullMonitoredVaultsCompanion values,
  ) async {
    await (_database.update(_database.recoverbullMonitoredVaults)..where(
          (entry) =>
              entry.server.equals(row.server) & entry.digest.equals(row.digest),
        ))
        .write(values);
  }

  Future<void> _alert(
    RecoverbullMonitoredVault row,
    int window,
    BackupAlertKind kind,
  ) async {
    await _database
        .into(_database.recoverbullAlerts)
        .insert(
          RecoverbullAlertsCompanion.insert(
            server: row.server,
            digest: row.digest,
            window: window,
            kind: kind.name,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  @override
  Stream<Result<BackupMonitoring, RecoverBullFailure>> watchStatus() {
    // The watched query establishes its subscription before the first read.
    final sqlChanges = _database
        .customSelect(
          'SELECT monitoring_revision FROM recoverbull_state',
          readsFrom: {
            _database.recoverbullState,
            _database.recoverbullMonitoredVaults,
            _database.recoverbullOwnOperations,
            _database.recoverbullAlerts,
          },
        )
        .watch();
    final events =
        StreamController<Result<BackupMonitoring, RecoverBullFailure>>();
    StreamSubscription<void>? changes;
    var reading = false;
    var pending = false;
    var cancelled = false;
    var ended = false;

    // A recoverable Exception from the merged source, whether the journal query
    // or the endpoint, stays a typed failure: publish one Err and end, as the
    // former `await for` boundary did. A dart:core Error remains a programmer
    // error and is forwarded as one.
    void fail(Object error, StackTrace stackTrace) {
      if (cancelled || ended) return;
      ended = true;
      if (error is Exception) {
        events.add(Err(recoverBullStorageFailure(error)));
      } else {
        events.addError(error, stackTrace);
      }
      unawaited(events.close());
    }

    // A generator suspended in `await for` never completes its cancellation on
    // this toolchain, so closing the presenter would wait forever. Read into an
    // explicit controller whose cancellation completes with its subscription.
    Future<void> publish() async {
      if (reading) {
        pending = true;
        return;
      }
      reading = true;
      try {
        do {
          pending = false;
          final result = await status();
          if (cancelled || ended) return;
          events.add(result);
        } while (pending && !cancelled);
      } on Exception catch (error, stackTrace) {
        fail(error, stackTrace);
      } finally {
        reading = false;
      }
    }

    events.onListen = () {
      changes = _withEndpointChanges(sqlChanges)
          .listen((_) => unawaited(publish()), onError: fail);
    };
    events.onCancel = () async {
      cancelled = true;
      final subscription = changes;
      changes = null;
      await subscription?.cancel();
    };
    return events.stream;
  }

  /// Re-reads and re-emits on an endpoint change even though no owner row
  /// changed: switching network changes the resolved server, not the journal.
  Stream<void> _withEndpointChanges(Stream<void> sqlChanges) {
    final external = _endpointChanges;
    if (external == null) return sqlChanges;
    final controller = StreamController<void>();
    StreamSubscription<void>? sql;
    StreamSubscription<void>? endpoint;
    controller.onListen = () {
      sql = sqlChanges.listen(controller.add, onError: controller.addError);
      endpoint = external.listen(controller.add, onError: controller.addError);
    };
    controller.onCancel = () async {
      await sql?.cancel();
      await endpoint?.cancel();
    };
    return controller.stream;
  }

  @override
  Future<Result<BackupMonitoring, RecoverBullFailure>> status() => _guard(
    () async {
      final state = await _state();
      final current = await _settings(state);
      if (current case Err(:final failure)) return Err(failure);
      final settings =
          (current as Ok<BackupSettings, RecoverBullFailure>).value;
      final server = settings.server.toString();
      final rows = await (_database.select(
        _database.recoverbullMonitoredVaults,
      )..where((row) => row.server.equals(server))).get();
      final alerts =
          await (_database.select(_database.recoverbullAlerts)..where(
                (row) =>
                    row.server.equals(server) & row.acknowledged.equals(false),
              ))
              .get();
      return Ok(
        BackupMonitoring(
          unknown:
              !_durable ||
              !settings.permissionGranted ||
              !settings.monitoringEnabled ||
              rows.isEmpty ||
              rows.any((row) => row.unknown),
          alerts: [
            for (final alert in alerts)
              BackupAlert(alert.id, BackupAlertKind.values.byName(alert.kind)),
          ],
        ),
      );
    },
  );

  @override
  Future<Result<void, RecoverBullFailure>> acknowledge(int acknowledgement) =>
      _guard(() async {
        final current = await _settings(await _state());
        if (current case Err(:final failure)) return Err(failure);
        final settings =
            (current as Ok<BackupSettings, RecoverBullFailure>).value;
        await (_database.update(_database.recoverbullAlerts)..where(
              (row) =>
                  row.server.equals(settings.server.toString()) &
                  row.id.equals(acknowledgement),
            ))
            .write(const RecoverbullAlertsCompanion(acknowledged: Value(true)));
        return const Ok(null);
      });

  Future<Result<T, RecoverBullFailure>> _guard<T>(
    Future<Result<T, RecoverBullFailure>> Function() action,
  ) async {
    try {
      return await _database.transaction(action);
    } on Exception catch (error) {
      final failure = recoverBullStorageFailure(error);
      log.warning(switch (failure) {
        RecoverBullStorageFullFailure() => 'recoverbull.storage.full',
        RecoverBullStorageDamagedFailure() => 'recoverbull.storage.damaged',
        _ => 'recoverbull.storage.write.failed',
      });
      return Err(failure);
    }
  }
}
