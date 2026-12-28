import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:labels/backup.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/setup.dart';
import 'package:backup_metadata/src/data/backup_metadata_repository_impl.dart';
import 'package:backup_metadata/src/data/backup_metadata_store.dart'
    show BackupMetadataGuardBusy, BackupMetadataStore;
import 'package:backup_metadata/src/domain/repositories/drive_backup_repository.dart';
import 'package:backup_metadata/src/domain/usecases/apply_restore_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/back_up_to_drive_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/back_up_to_folder_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/preview_restore_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/run_backup_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/configure_backup_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/get_backup_status_usecase.dart';
import 'package:backup_metadata/src/presentation/backup_metadata_settings_cubit.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:crypto/crypto.dart';
import 'package:backup_metadata/src/data/backup_folder_grant_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/fake_backup_secrets.dart';
import 'support/fake_folder_platform.dart';
import 'support/memory_backup_storage.dart';

typedef BackupSelectionView = (bool, BackupDestination?, String?);

void main() {
  late Directory directory;
  late String path;
  late MemoryBackupStorage storage;
  late _Inventory inventory;
  late _Labels labels;
  late FakeBackupSecrets secrets;

  BackupMetadataRepositoryImpl repository([
    String? statePath,
    BackupMetadataCodec codec = const _Codec(),
    BackupAttentionPort? attention,
  ]) => BackupMetadataRepositoryImpl(
    store: BackupMetadataStore(path: statePath ?? path, key: testJournalKey),
    inventory: inventory,
    labels: labels,
    secrets: secrets,
    codec: codec,
    storages: [storage],
    attention: attention,
  );

  Future<void> enable([String? statePath]) async {
    expect(
      await repository(statePath).configure(
        destination: storage.destination,
        groups: {'group'},
        deleteOwnedFiles: false,
      ),
      isA<Ok<void, BackupMetadataFailure>>(),
    );
  }

  Future<BackupGroupStatus> run([String? statePath]) async {
    final result = await repository(statePath).run();
    return result.fold(
      (status) => status.groups.single,
      (failure) => throw StateError(failure.runtimeType.toString()),
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('backup-metadata-test');
    path = '${directory.path}/metadata.sqlite';
    storage = MemoryBackupStorage();
    inventory = _Inventory();
    labels = _Labels();
    secrets = FakeBackupSecrets();
  });

  tearDown(() async => directory.delete(recursive: true));

  test(
    'local summary reports off without creating a journal or connecting',
    () async {
      final result = await repository().summary();
      expect(
        result,
        isA<Ok<BackupSummary, BackupMetadataFailure>>().having(
          (summary) => summary.value.enabled,
          'enabled',
          isFalse,
        ),
      );
      expect(File(path).existsSync(), isFalse);
      expect(storage.scopes, isEmpty);
    },
  );

  group('automatic Drive verification', () {
    late BackupMetadataRepositoryImpl engine;
    late BackupMetadataStore store;

    Future<BackupRunStatus> automatic() async =>
        (await engine.run(automatic: true)).fold(
          (status) => status,
          (failure) => throw StateError(failure.runtimeType.toString()),
        );

    Future<void> select(Set<String> groups) async {
      expect(
        await engine.configure(
          destination: BackupDestination.googleDrive,
          groups: groups,
          deleteOwnedFiles: false,
        ),
        isA<Ok>(),
      );
      storage.scopes.clear();
    }

    setUp(() {
      engine = repository();
      store = BackupMetadataStore(path: path, key: testJournalKey);
    });

    test('the first run authorizes and writes every selected group', () async {
      inventory.extraParents = 1;
      await select({'group', 'extra-0'});

      final status = await automatic();

      expect(storage.scopes, ['scope']);
      expect(storage.created, 2);
      expect(status.groups, hasLength(2));
      expect(status.groups.every((group) => !group.pendingChanges), isTrue);
    });

    test(
      'every unchanged group keeps its verified timestamp locally',
      () async {
        inventory.extraParents = 1;
        await select({'group', 'extra-0'});
        final original = await automatic();
        storage.scopes.clear();
        var listings = 0;
        storage.onList = () async => listings++;
        final priorCaptures = labels.captures;

        final unchanged = await automatic();

        expect(storage.scopes, isEmpty);
        expect(listings, 0);
        expect(storage.created, 2);
        expect(labels.captures - priorCaptures, 2);
        expect(
          unchanged.groups.every((group) => !group.pendingChanges),
          isTrue,
        );
        expect(
          unchanged.groups.map((group) => group.lastDurableBackup),
          original.groups.map((group) => group.lastDurableBackup),
        );
      },
    );

    test(
      'a change in one group authorizes and uploads only that group',
      () async {
        inventory.extraParents = 1;
        await select({'group', 'extra-0'});
        await automatic();
        inventory.descriptor = 'changed descriptor';
        storage.scopes.clear();
        final priorCaptures = labels.captures;

        final status = await automatic();

        expect(storage.scopes, ['scope']);
        expect(storage.created, 3);
        expect(
          labels.captures - priorCaptures,
          2,
          reason: 'reuses local capture',
        );
        expect(status.groups.every((group) => !group.pendingChanges), isTrue);
      },
    );

    test('an older matching digest does not satisfy the local check', () async {
      await select({'group'});
      await automatic();
      labels.revision = 1;
      await automatic();
      storage.scopes.clear();
      labels.revision = 0;

      await automatic();

      expect(storage.scopes, ['scope']);
      expect(storage.created, 3);
    });

    test('a capture error still authorizes and reports the failure', () async {
      await select({'group'});
      await automatic();
      storage.scopes.clear();
      labels.skipped = 1;

      final status = await automatic();

      expect(storage.scopes, ['scope']);
      expect(storage.created, 1);
      expect(status.groups.single.skippedCount, 1);
      expect(
        status.groups.single.actionNeeded,
        BackupActionReason.incompleteCapture,
      );
    });

    test('a missing selected group prevents the shortcut', () async {
      inventory.extraParents = 1;
      await select({'group', 'extra-0'});
      await automatic();
      storage.scopes.clear();
      inventory.extraParents = 0;

      await automatic();

      expect(storage.scopes, ['scope']);
      expect(storage.created, 2);
    });

    test('all selected groups missing leaves Drive untouched', () async {
      inventory.extraParents = 1;
      await select({'extra-0'});
      inventory.extraParents = 0;
      var listings = 0;
      storage.onList = () async => listings++;

      await automatic();

      expect(storage.scopes, isEmpty);
      expect(listings, 0);
    });

    test('an ambiguous selected group prevents the shortcut', () async {
      await select({'group'});
      await automatic();
      storage.scopes.clear();
      inventory.ambiguous = true;

      final status = await automatic();

      expect(storage.scopes, ['scope']);
      expect(status.groups.single.actionNeeded, BackupActionReason.ambiguous);
    });

    test('a replacement selection cannot reuse an older generation', () async {
      await select({'group'});
      await automatic();
      expect(
        await engine.configure(
          destination: null,
          groups: {},
          deleteOwnedFiles: false,
        ),
        isA<Ok>(),
      );
      await select({'group'});

      await automatic();

      expect(storage.scopes, ['scope']);
      expect(storage.created, 2);
    });

    for (final hasPick in [false, true]) {
      test('a staged selection ${hasPick ? 'with' : 'without'} a pick verifies '
          'remotely without discarding the stage', () async {
        await select({'group'});
        await automatic();
        storage.scopes.clear();
        if (hasPick) storage.leavePending('scope', 'a');
        final pick = storage.pendingPick('scope');
        final token = await store.locked(
          (state) async => state.stage(BackupDestination.googleDrive, 'a', {
            'group',
          }, pick: pick),
          view: 'scope',
        );

        await automatic();

        expect(storage.scopes, ['scope']);
        expect(storage.pendingPick('scope'), pick);
        expect(
          await store.locked(
            (state) async => state.selection.pendingToken,
            view: 'scope',
          ),
          token,
        );
      });
    }

    test(
      'an interrupted replacement is reconciled at the same digest',
      () async {
        await select({'group'});
        await automatic();
        storage.objects.clear();
        storage.failAfterCreate = true;
        expect((await run()).failure, isNotNull);
        storage.failAfterCreate = false;
        storage.scopes.clear();

        final resumed = await automatic();

        expect(storage.scopes, ['scope']);
        expect(storage.created, 2, reason: 'acknowledges the interrupted copy');
        expect(resumed.groups.single.pendingChanges, isFalse);
        storage.scopes.clear();
        await automatic();
        expect(
          storage.scopes,
          isEmpty,
          reason: 'the intent has been reconciled',
        );
      },
    );

    test('a reserved retry is settled even when content reverted', () async {
      await select({'group'});
      await automatic();
      labels.revision = 1;
      storage.failCreate = true;
      expect((await run()).failure, isNotNull);
      storage.failCreate = false;
      labels.revision = 0;
      await store.locked((state) async {
        final selection = state.selection;
        // A failed seal can leave a reservation before any intent exists.
        state.discardIntent((
          destination: BackupDestination.googleDrive,
          account: 'a',
          group: 'group',
          lineage: selection.lineage,
          generation: selection.generation,
        ));
      }, view: 'scope');
      storage.scopes.clear();

      final status = await automatic();

      expect(storage.scopes, ['scope']);
      expect(storage.created, 1);
      expect(status.groups.single.pendingChanges, isFalse);
      storage.scopes.clear();
      await automatic();
      expect(storage.scopes, isEmpty);
    });

    test(
      'an unresolved alert is cleared only after remote verification',
      () async {
        await select({'group'});
        await automatic();
        storage.scopes.clear();
        expect(
          await store.locked(
            (state) async => state.claimAttention(),
            view: 'scope',
          ),
          isTrue,
        );

        await automatic();

        expect(storage.scopes, ['scope']);
        expect(
          await store.locked(
            (state) async => state.attentionClaimed,
            view: 'scope',
          ),
          isFalse,
        );
      },
    );

    test('a journal-only result does not log a remote recovery', () async {
      await select({'group'});
      await automatic();
      storage.failAuthorize = const BackupStorageUnavailableFailure();
      final messages = <String>[];
      final subscription = log.logger.logger.onRecord.listen(
        (record) => messages.add(record.message),
      );
      addTearDown(subscription.cancel);
      // A manual failure is logged, but never claims an alert.
      expect(await engine.run(), isA<Ok>());
      await pumpEventQueue();
      expect(
        messages.where((message) => message.contains('run.failed')),
        hasLength(1),
      );
      storage.failAuthorize = null;
      storage.scopes.clear();

      await automatic();

      await pumpEventQueue();
      expect(storage.scopes, isEmpty);
      expect(
        messages.where((message) => message.contains('run.recovered')),
        isEmpty,
      );

      expect(await engine.run(), isA<Ok>());
      await pumpEventQueue();
      expect(
        messages.where((message) => message.contains('run.recovered')),
        hasLength(1),
      );
    });

    test('status verifies and Back up now repairs a deleted copy', () async {
      await select({'group'});
      await automatic();
      storage.objects.clear();
      storage.scopes.clear();

      final status = (await engine.status()).fold(
        (status) => status,
        (failure) => throw StateError(failure.runtimeType.toString()),
      );
      expect(storage.scopes, ['scope']);
      expect(status.groups.single.pendingChanges, isTrue);
      expect(storage.created, 1);
      storage.scopes.clear();

      final repaired = await run();

      expect(storage.scopes, ['scope']);
      expect(storage.created, 2);
      expect(repaired.pendingChanges, isFalse);
      expect(storage.objects, hasLength(1));
    });
  });

  group('confirmed Drive backup', () {
    const account = StorageAccount(id: 'a');
    const other = StorageAccount(id: 'b');
    late BackupMetadataRepositoryImpl engine;
    late BackUpToDriveUsecase driveBackup;
    late BackupMetadataTrigger trigger;
    late BackupMetadataStore store;

    ({BackUpToDriveUsecase driveBackup, BackupMetadataTrigger trigger}) open(
      BackupMetadataRepositoryImpl repo, {
      Future<void> Function()? afterAutomatic,
    }) {
      final run = RunBackupUsecase(repo, secrets);
      return (
        driveBackup: BackUpToDriveUsecase(repo, run),
        trigger: BackupMetadataTrigger(
          run: run,
          changes: const [],
          hasJournal: () => File(path).existsSync(),
          afterRun: afterAutomatic ?? () async {},
        ),
      );
    }

    setUp(() {
      engine = repository();
      (:driveBackup, :trigger) = open(engine);
      store = BackupMetadataStore(path: path, key: testJournalKey);
      addTearDown(trigger.dispose);
    });

    T value<T>(Result<T, BackupMetadataFailure> result) => result.fold(
      (value) => value,
      (failure) => throw StateError(failure.runtimeType.toString()),
    );

    Future<DriveBackupPlan> inspect([
      StorageAccount expected = account,
    ]) async => value(await driveBackup.inspect(expected.id));

    Future<Result<DriveBackupCreation, BackupMetadataFailure>> confirm(
      DriveBackupPlan offer, {
      StorageAccount written = account,
    }) => driveBackup.execute(
      offer,
      writtenVaultAccount: written.id,
      afterRun: () async {},
    );

    Future<void> select(
      BackupDestination destination,
      StorageAccount selected,
    ) => store.locked((state) async {
      state.configure(
        destination: destination,
        account: selected.id,
        groups: {'group'},
      );
    }, view: 'scope');

    test(
      'off enables Drive and verifies every eligible copy without a picker',
      () async {
        inventory.extraParents = 1;
        final offer = await inspect();
        expect(offer.state, DriveBackupState.off);
        expect(storage.scopes, isEmpty, reason: 'inspection never authorizes');
        expect(value(await confirm(offer)), isA<DriveBackupCopiesVerified>());
        final status = value(await engine.status());
        expect(status.destination, BackupDestination.googleDrive);
        expect(status.account, account.id);
        expect(status.groups.where((g) => g.included), hasLength(2));
        expect(storage.created, 2);
        expect(storage.interactiveAuthorizations, 0);
      },
    );

    test(
      'same account expands a configured subset to all eligible groups',
      () async {
        await select(BackupDestination.googleDrive, account);
        inventory.extraParents = 2;
        inventory.ambiguous = true;
        final offer = await inspect();
        expect(offer.state, DriveBackupState.sameAccount);
        expect(value(await confirm(offer)), isA<DriveBackupCopiesVerified>());
        final status = value(await engine.status());
        expect(
          status.groups.where((g) => g.included).map((g) => g.group.id),
          unorderedEquals(['extra-0', 'extra-1']),
        );
        expect(storage.interactiveAuthorizations, 0);
      },
    );

    test(
      'a folder and a different Drive account both count as elsewhere',
      () async {
        await select(BackupDestination.folder, account);
        expect((await inspect()).state, DriveBackupState.elsewhere);
        await select(BackupDestination.googleDrive, other);
        final offer = await inspect();
        expect(offer.state, DriveBackupState.elsewhere);
        expect(value(await confirm(offer)), isA<DriveBackupCopiesVerified>());
        expect(storage.accounts[other.id], isNull);
        expect(storage.created, 1);
        expect(storage.interactiveAuthorizations, 0);
      },
    );

    for (final change in [
      'view',
      'generation',
      'groups',
      'vault account',
      'Drive account',
    ]) {
      test(
        'a changed $change makes consent stale before any storage access',
        () async {
          final offer = await inspect();
          switch (change) {
            case 'view':
              secrets.reopen();
            case 'generation':
              await select(BackupDestination.folder, account);
            case 'groups':
              inventory.extraParents++;
            case 'Drive account':
              storage.accountId = other.id;
          }
          expect(
            await confirm(
              offer,
              written: change == 'vault account' ? other : account,
            ),
            isA<Ok<DriveBackupCreation, BackupMetadataFailure>>().having(
              (result) => result.value,
              'unapplied change',
              isA<DriveBackupChangeNotApplied>().having(
                (change) => change.cause,
                'cause',
                isA<BackupMetadataStalePlanFailure>(),
              ),
            ),
          );
          expect(storage.interactiveAuthorizations, 0);
          expect(storage.created, 0);
        },
      );
    }

    test(
      'account switch at the last inventory read preserves the selection',
      () async {
        await select(BackupDestination.folder, other);
        final offer = await inspect();
        final inspectionReads = inventory.calls;
        inventory.onRead = () {
          if (inventory.calls == inspectionReads + 2) {
            storage.accountId = other.id;
          }
        };

        await confirm(offer);

        expect(storage.accountId, other.id);
        final selection = await store.locked(
          (state) async => state.selection,
          view: 'scope',
        );
        expect(selection.destination, BackupDestination.folder);
        expect(selection.account, other.id);
        expect(selection.groups, {'group'});
        expect(storage.created, 0);
      },
    );

    for (final afterCommit in [false, true]) {
      test(
        'settlement failure ${afterCommit ? 'after' : 'before'} configure is classified from the journal',
        () async {
          final offer = await inspect();
          storage.failReconcile = (selected) =>
              (selected == account.id) == afterCommit
              ? const BackupStorageUnavailableFailure()
              : null;
          expect(
            value(await confirm(offer)),
            afterCommit
                ? isA<DriveBackupConfiguredForRetry>()
                : isA<DriveBackupNotConfiguredForAccount>(),
          );
          expect(
            (await inspect()).state,
            afterCommit ? DriveBackupState.sameAccount : DriveBackupState.off,
          );
          expect(storage.created, 0);
        },
      );
    }

    test('failed extension leaves the existing account configured', () async {
      await select(BackupDestination.googleDrive, account);
      inventory.extraParents = 1;
      final offer = await inspect();
      storage.failReconcile = (_) => const BackupStorageUnavailableFailure();

      final result = value(await confirm(offer));
      expect(result, isA<DriveBackupChangeNotApplied>());
      expect((await inspect()).state, DriveBackupState.sameAccount);
      final selection = await store.locked(
        (state) async => state.selection,
        view: 'scope',
      );
      expect(selection.groups, {'group'});
      expect(storage.created, 0);
    });

    test('first upload failure retries through the trigger after reopening the journal', () async {
      storage.failCreate = true;
      expect(
        value(await confirm(await inspect())),
        isA<DriveBackupConfiguredForRetry>(),
      );
      expect(storage.created, 0);
      storage.failCreate = false;
      final reopened = repository();
      final retry = open(reopened).trigger;
      addTearDown(retry.dispose);
      await retry.onResumed();
      final status = value(await reopened.status()).groups.single;
      expect(status.pendingChanges, isFalse);
      expect(status.failure, isNull);
      expect(status.lastDurableBackup, isNotNull);
      expect(storage.created, 1);
      expect(storage.interactiveAuthorizations, 0);
    });

    test('a partially saved Drive run still needs a retry', () async {
      inventory.extraParents = 1;
      var captured = 0;
      labels.onCapture = () {
        if (++captured == 2) storage.failCreate = true;
      };

      expect(
        value(await confirm(await inspect())),
        isA<DriveBackupConfiguredForRetry>(),
      );
      expect(storage.created, 1);
      expect(storage.objects, hasLength(1));
    });

    test(
      'an old verified copy does not prove a changed snapshot was backed up',
      () async {
        expect(
          value(await confirm(await inspect())),
          isA<DriveBackupCopiesVerified>(),
        );
        labels.revision++;
        storage.failCreate = true;
        expect(
          value(await confirm(await inspect())),
          isA<DriveBackupConfiguredForRetry>(),
        );
        expect(
          value(await engine.status()).groups.single.lastDurableBackup,
          isNotNull,
        );
        expect(storage.created, 1);
      },
    );

    test('an unreadable journal is indeterminate', () async {
      final offer = await inspect();
      await File(path).writeAsString('not a database', flush: true);
      expect(
        await confirm(offer),
        isA<Err<DriveBackupCreation, BackupMetadataFailure>>(),
      );
      expect(storage.scopes, isEmpty);
    });

    test(
      'a concurrent trigger and confirmed Drive run do not duplicate a copy',
      () async {
        await select(BackupDestination.googleDrive, account);
        final offer = await inspect();
        final listing = Completer<void>();
        final release = Completer<void>();
        storage.onList = () async {
          if (listing.isCompleted) return;
          listing.complete();
          await release.future;
        };
        final automatic = trigger.onResumed();
        await listing.future;
        final confirmed = confirm(offer);
        release.complete();
        await automatic;
        expect(value(await confirmed), isA<DriveBackupCopiesVerified>());
        expect(storage.created, 1);
        expect(storage.interactiveAuthorizations, 0);
      },
    );

    test('a queued Drive run cannot verify a superseding selection', () async {
      await select(BackupDestination.googleDrive, account);
      final automaticFinished = Completer<void>();
      final release = Completer<void>();
      final shared = open(
        engine,
        afterAutomatic: () async {
          automaticFinished.complete();
          await release.future;
        },
      );
      driveBackup = shared.driveBackup;
      addTearDown(shared.trigger.dispose);
      final automatic = shared.trigger.onResumed();
      await automaticFinished.future;
      final offer = await inspect();
      final configured = Completer<void>();
      storage.failReconcile = (_) {
        if (storage.reconciles == 3) configured.complete();
        return null;
      };
      final confirmed = confirm(offer);
      await configured.future;
      await select(BackupDestination.folder, other);
      release.complete();
      await automatic;
      expect(
        await confirmed,
        isA<Err<DriveBackupCreation, BackupMetadataFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<BackupMetadataStalePlanFailure>(),
        ),
      );
      expect(
        storage.created,
        1,
        reason: 'only the earlier automatic run wrote',
      );
    });
  });

  test('skips a matching digest only while its object is listed', () async {
    await enable();
    expect((await run()).pendingChanges, isFalse);
    await run();
    expect(storage.created, 1);

    expect(secrets.reservations, 1);
    storage.objects.clear();

    // Replacing a verified object requires a fresh reservation.
    expect((await run()).lastDurableBackup, isNotNull);
    expect(storage.created, 2);
    expect(secrets.reservations, 2);
    expect(secrets.sealedUnder.toSet(), hasLength(2));
  });

  test(
    'a listed Drive object whose content changed is neither skipped nor kept',
    () async {
      await enable();
      for (var revision = 0; revision < 3; revision++) {
        labels.revision = revision;
        await run();
      }
      expect(storage.created, 3);
      final oldest = storage.objects.keys.singleWhere(
        (object) => object.id == '1',
      );
      final newest = storage.objects.keys.singleWhere(
        (object) => object.id == '3',
      );
      // Same identifier, still listed as durable, different content.
      storage.objects[newest] = Uint8List.fromList([1, 2, 3]);

      await run();

      expect(storage.created, 4, reason: 'the damaged copy is rewritten');
      expect(storage.deleted, isEmpty, reason: 'no valid copy is pruned');
      expect(storage.objects.keys, contains(oldest));
    },
  );

  test(
    'a new generation reserves one path and seals exactly under it',
    () async {
      await enable();
      await run();
      expect(secrets.reservations, 1);
      final first = secrets.sealedUnder.single;

      labels.revision = 1;
      await run();

      expect(storage.created, 2);
      expect(secrets.reservations, 2);
      expect(secrets.sealedUnder, [first, "1608'/1'/2'"]);
      // The child exists in the inventory before the file is sealed, so the
      // registry the codec serializes can name it.
      expect(
        secrets.registry.map((record) => record.path),
        containsAll([first, "1608'/1'/2'"]),
      );
    },
  );

  test('a failed upload retries under the same path and then skips', () async {
    await enable();
    storage.failCreate = true;

    final failed = await run();
    expect(failed.failure, isNotNull);
    expect(storage.created, 0);
    expect(secrets.reservations, 1);

    storage.failCreate = false;
    await run();
    expect(storage.created, 1);
    expect(secrets.reservations, 1, reason: 'the retry reuses the reservation');
    expect(secrets.sealedUnder.toSet(), hasLength(1));

    // The content did not change while the failure was retried, so the next
    // run uploads nothing more.
    await run();
    expect(storage.created, 1);
    expect(secrets.reservations, 1);
  });

  test(
    'publishes after descriptor changes even with unchanged labels',
    () async {
      await enable();
      await run();

      inventory.descriptor = 'another descriptor';

      final status = await run();
      expect(storage.created, 2);
      expect(status.previousVersionKept, isTrue);
    },
  );

  test(
    'a changed account sends nothing until the user chooses again',
    () async {
      await enable();
      await run();
      expect(storage.created, 1);

      storage.accountId = 'b';
      final changed = await run();
      expect(changed.failure, isA<BackupMetadataAccountChangedFailure>());
      expect(changed.actionNeeded, BackupActionReason.accountChanged);
      expect(storage.created, 1, reason: 'nothing was sent to the new account');
      expect(storage.objects, isEmpty);

      // The grant is back on the confirmed account: the run resumes.
      storage.accountId = 'a';
      expect((await run()).failure, isNull);
      expect(storage.created, 1, reason: 'unchanged content is not re-sent');

      // Choosing the other account again is an explicit configuration.
      storage.accountId = 'b';
      storage.discoveryAccountId = 'b';
      await enable();
      await run();
      expect(storage.created, 2);
      expect(storage.objects, hasLength(1));
    },
  );

  test(
    'reconciles a create whose acknowledgement was lost on restart',
    () async {
      await enable();
      storage.failAfterCreate = true;
      final incomplete = await run();
      expect(incomplete.actionNeeded, isNotNull);
      expect(incomplete.lastDurableBackup, isNull);

      storage.failAfterCreate = false;

      final resumed = await run();
      expect(resumed.lastDurableBackup, isNotNull);
      expect(resumed.pendingChanges, isFalse);
      expect(storage.created, 1);
    },
  );

  test(
    'prunes only its own durable generations and lists foreign backups',
    () async {
      final otherPath = '${directory.path}/another-installation.sqlite';
      await enable(otherPath);
      await run(otherPath);
      final foreign = storage.objects.keys.single;

      await enable();
      for (var revision = 0; revision < 3; revision++) {
        labels.revision = revision;
        await run();
      }

      expect(storage.deleted, isEmpty);
      labels.revision = 3;
      await run();
      expect(storage.deleted, ['2']);
      expect(storage.objects, contains(foreign));
      await run();
      expect(storage.created, 5);
      final discovered = await repository().discover(storage.destination);
      expect(
        discovered.fold(
          (backups) => backups.map((backup) => backup.storedAt?.second),
          (_) => const <int>[],
        ),
        [5, 4, 3, 1],
      );
    },
  );

  test('a failed prune keeps every generation for the next run', () async {
    await enable();
    for (var revision = 0; revision < 3; revision++) {
      labels.revision = revision;
      await run();
    }
    storage.failDelete = true;
    labels.revision = 3;
    final failed = await run();
    expect(failed.actionNeeded, isNotNull);
    expect(storage.objects, hasLength(4));
    expect(storage.deleted, isEmpty);

    storage.failDelete = false;
    storage.scopes.clear();
    expect(await repository().run(automatic: true), isA<Ok>());
    expect(storage.scopes, ['scope'], reason: 'retention still needs cleanup');
    expect(storage.deleted, ['1']);
    expect(storage.objects, hasLength(3));
    expect(storage.created, 4);
  });

  test('a corrupt fourth read-back leaves three durable copies', () async {
    storage = MemoryBackupStorage(destination: BackupDestination.folder);
    await enable();
    for (var revision = 0; revision < 3; revision++) {
      labels.revision = revision;
      await run();
    }
    storage.corruptRead = true;
    labels.revision = 3;
    final failed = await run();
    expect(failed.actionNeeded, isNotNull);
    expect(storage.deleted, isEmpty);
    expect(storage.objects, hasLength(4));
    storage.corruptRead = false;
    final discovered = await repository().discover(storage.destination);
    expect(discovered.fold((copies) => copies.length, (_) => 0), 4);
  });

  test(
    'keeps old durable generations until the iCloud upload becomes durable',
    () async {
      storage = MemoryBackupStorage(destination: BackupDestination.iCloud);
      await enable();
      await run();
      labels.revision = 1;
      await run();
      labels.revision = 2;
      await run();
      final previousStorage = storage;
      storage =
          MemoryBackupStorage(
              destination: BackupDestination.iCloud,
              durability: Durability.pending,
            )
            ..accounts.addAll(previousStorage.accounts)
            ..created = previousStorage.created;
      labels.revision = 3;

      final pending = await run();

      expect(pending.previousVersionKept, isTrue);
      expect(pending.pendingChanges, isTrue);
      expect(storage.deleted, isEmpty);
      expect(storage.objects, hasLength(4));

      final uploaded = storage.objects.entries.singleWhere(
        (entry) => entry.key.durability == Durability.pending,
      );
      final pendingObject = uploaded.key;
      storage.objects
        ..remove(pendingObject)
        ..[StoredObject(
              id: pendingObject.id,
              name: pendingObject.name,
              size: pendingObject.size,
              createdAt: pendingObject.createdAt,
              durability: Durability.durable,
            )] =
            uploaded.value;

      final durable = await run();
      expect(durable.pendingChanges, isFalse);
      expect(durable.previousVersionKept, isTrue);
      expect(storage.deleted, ['1']);
      expect(storage.created, 4);
    },
  );

  Uint8List envelopeFor(int revision) => Uint8List.fromList(
    utf8.encode(jsonEncode([inventory.descriptor, revision.toString()])),
  );

  StoredObject objectById(String id) =>
      storage.objects.keys.singleWhere((object) => object.id == id);

  Uint8List corruptSecondGeneration() {
    final second = objectById('2');
    final damaged = Uint8List.fromList([31, 41, 59]);
    storage.objects.remove(second);
    final pending = StoredObject(
      id: second.id,
      name: second.name,
      createdAt: second.createdAt,
      size: damaged.length,
      durability: Durability.pending,
    );
    storage.objects[pending] = damaged;
    expect(objectById('2').durability, Durability.pending);
    expect(storage.objects[pending], orderedEquals(damaged));
    return damaged;
  }

  Future<void> seedFolderGenerations() async {
    storage = MemoryBackupStorage(destination: BackupDestination.folder);
    await enable();
    labels.revision = 0;
    await run();
    labels.revision = 1;
    await run();
    expect(storage.created, 2);
    expect(storage.objects[objectById('1')], orderedEquals(envelopeFor(0)));
    expect(storage.objects[objectById('2')], orderedEquals(envelopeFor(1)));
  }

  test('restore discovery never moves the configured destination', () async {
    await enable();
    await run();
    expect(storage.created, 1);
    final configured = objectById('1');

    storage.discoveryAccountId = 'b';
    storage.accounts['b'] = {
      StoredObject(
        id: 'from-b',
        name: 'bull-data-fromb.bullmeta',
        size: envelopeFor(0).length,
        createdAt: DateTime.utc(2026, 1, 2),
        durability: Durability.durable,
      ): envelopeFor(
        0,
      ),
    };

    final discovered = await repository().discover(storage.destination);

    expect(
      discovered.fold((backups) => backups.single.storedAt, (_) => null),
      DateTime.utc(2026, 1, 2),
    );
    expect(storage.accountId, 'a', reason: 'browsing is not a configuration');
    expect(storage.interactiveAuthorizations, 1);
    expect(storage.discoveries, 1);

    await run();
    expect(storage.accounts['b'], hasLength(1));
    expect(storage.objects.keys, [configured]);
    expect(storage.created, 1);
  });

  test(
    'a persistently damaged pending upload is retired and replaced',
    () async {
      storage = MemoryBackupStorage(destination: BackupDestination.folder);
      await enable();
      storage.failAfterCreate = true;
      expect((await run()).actionNeeded, isNotNull);
      final damaged = objectById('1');
      final damagedBytes = Uint8List.fromList([1, 2, 3, 4, 5]);
      storage.objects[damaged] = damagedBytes;
      storage.failAfterCreate = false;

      final repaired = await run();

      expect(repaired.pendingChanges, isFalse);
      expect(repaired.lastDurableBackup, isNotNull);
      expect(
        storage.created,
        2,
        reason: 'a confirmed mismatch must not block the group forever',
      );
      expect(storage.objects, hasLength(2));
      expect(storage.objects[damaged], orderedEquals(damagedBytes));
      expect(storage.objects[objectById('2')], orderedEquals(envelopeFor(0)));
      expect(storage.deleted, isEmpty);
    },
  );

  test(
    'discovery reports a decode failure instead of an empty destination',
    () async {
      await enable();
      await run();
      final broken = StoredObject(
        id: 'broken',
        name: 'bull-data-broken.bullmeta',
        size: 6,
        createdAt: DateTime.utc(2026, 1, 3),
        durability: Durability.durable,
      );
      storage.objects.clear();
      storage.objects[broken] = Uint8List.fromList(utf8.encode('broken'));

      final result = await repository(
        null,
        const _BrokenCodec(),
      ).discover(storage.destination);

      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataUnexpectedFailure>(),
      );
    },
  );

  test('discovery reports a truncated listing with no matches', () async {
    final bytes = Uint8List(0);
    for (var i = 0; i < 129; i++) {
      storage.objects[StoredObject(
            id: 'other-$i',
            name: 'other-$i',
            durability: Durability.durable,
          )] =
          bytes;
    }
    var downloads = 0;
    storage.onRead = () async {
      downloads++;
    };

    final result = await repository().discover(storage.destination);

    expect(
      result.fold((_) => null, (failure) => failure),
      isA<BackupMetadataScanIncompleteFailure>(),
    );
    expect(downloads, 0);
  });

  test('discovery tries eligible parents up to the attempt limit', () async {
    await enable();
    await run();
    inventory.extraParents = 256;
    secrets.authenticatingParent = '01234567';

    final result = await repository().discover(storage.destination);
    final backups = result.fold(
      (value) => value,
      (failure) => throw StateError('$failure'),
    );

    expect(backups.single.group.id, 'group');
    expect(backups.single.discoveryIncomplete, isTrue);
  });

  test('discovery marks matches incomplete at the download limit', () async {
    final bytes = envelopeFor(0);
    for (var i = 0; i < 33; i++) {
      storage.objects[StoredObject(
            id: '$i',
            name: 'bull-data-$i.bullmeta',
            size: bytes.length,
            durability: Durability.durable,
          )] =
          bytes;
    }
    var downloads = 0;
    storage.onRead = () async {
      downloads++;
    };

    final result = await repository().discover(storage.destination);
    final backups = result.fold(
      (value) => value,
      (failure) => throw StateError('$failure'),
    );

    expect(downloads, 32);
    expect(backups, hasLength(32));
    expect(backups.every((backup) => backup.discoveryIncomplete), isTrue);
  });

  test('discovery keeps a usable copy when another fails to decode', () async {
    await enable();
    await run();
    final usable = objectById('1');
    storage.objects[StoredObject(
      id: 'broken',
      name: 'bull-data-broken.bullmeta',
      size: 6,
      createdAt: DateTime.utc(2026, 1, 3),
      durability: Durability.durable,
    )] = Uint8List.fromList(
      utf8.encode('broken'),
    );

    final discovered = await repository(
      null,
      const _BrokenCodec(),
    ).discover(storage.destination);

    expect(
      discovered.fold(
        (backups) => backups.map((backup) => backup.storedAt),
        (_) => const <DateTime?>[],
      ),
      [usable.createdAt],
    );
  });

  test(
    'folder repairs unchanged digest when latest receipt no longer matches',
    () async {
      await seedFolderGenerations();
      corruptSecondGeneration();

      await run();

      expect(
        storage.created,
        3,
        reason: 'a pending same-id object cannot satisfy the unchanged digest',
      );
      expect(storage.objects[objectById('1')], orderedEquals(envelopeFor(0)));
      expect(storage.objects[objectById('3')], orderedEquals(envelopeFor(1)));
      expect(objectById('3').durability, Durability.durable);
    },
  );

  test(
    'folder keeps the previous readable generation after a corrupt latest',
    () async {
      await seedFolderGenerations();
      final damaged = corruptSecondGeneration();
      labels.revision = 2;

      await run();

      expect(storage.created, 3);
      expect(storage.objects[objectById('3')], orderedEquals(envelopeFor(2)));
      expect(storage.objects[objectById('2')], orderedEquals(damaged));
      final fallback = storage.objects.entries
          .where((entry) => entry.key.id == '1')
          .map((entry) => entry.value)
          .firstOrNull;
      expect(
        fallback,
        orderedEquals(envelopeFor(0)),
        reason: 'G3 and corrupt same-id G2 cannot justify pruning readable G1',
      );
      expect(storage.deleted, isNot(contains('1')));
    },
  );

  test('a transient pending-folder read does not replace or prune', () async {
    await seedFolderGenerations();
    corruptSecondGeneration();
    storage.unavailableReads.add('2');

    final unchanged = await run();

    expect(unchanged.actionNeeded, BackupActionReason.unavailable);
    expect(storage.created, 2);
    expect(storage.deleted, isEmpty);

    labels.revision = 2;
    final changed = await run();

    expect(changed.actionNeeded, BackupActionReason.unavailable);
    expect(storage.created, 3);
    expect(storage.deleted, isEmpty);
    expect(storage.objects[objectById('1')], orderedEquals(envelopeFor(0)));
    expect(storage.objects[objectById('3')], orderedEquals(envelopeFor(2)));

    expect((await run()).actionNeeded, BackupActionReason.unavailable);
    expect(storage.created, 3);
    expect(storage.deleted, isEmpty);
  });

  test('does not acknowledge a capture with unreadable rows', () async {
    await enable();
    await run();
    labels.skipped = 1;

    final status = await run();

    expect(status.actionNeeded, BackupActionReason.incompleteCapture);
    expect(status.skippedCount, 1);
    expect(status.pendingChanges, isTrue);
    expect(status.lastDurableBackup, isNotNull);
    expect(storage.created, 1);
  });

  test('folder durability requires matching read-back bytes', () async {
    storage = MemoryBackupStorage(
      destination: BackupDestination.folder,
      durability: Durability.pending,
    )..corruptRead = true;
    await enable();
    final incomplete = await run();
    expect(incomplete.lastDurableBackup, isNull);
    expect(incomplete.actionNeeded, isNotNull);

    storage.corruptRead = false;

    expect((await run()).lastDurableBackup, isNotNull);
    expect(storage.created, 1);
  });

  test('disable with deletion preserves foreign files', () async {
    final otherPath = '${directory.path}/another-installation.sqlite';
    await enable(otherPath);
    await run(otherPath);
    final foreign = storage.objects.keys.single;
    await enable();
    await run();

    expect(
      await repository().configure(
        destination: null,
        groups: {},
        deleteOwnedFiles: true,
      ),
      isA<Ok<void, BackupMetadataFailure>>(),
    );
    expect(storage.objects.keys, [foreign]);
    expect((await run()).included, isFalse);
  });

  test('restore apply surfaces a stale plan from the labels port', () async {
    final plan = MergePlan(
      groupId: 'group',
      baseDigest: 'stale',
      additions: [],
      unchanged: 0,
      conflicts: [],
      freezes: [],
    );
    final group = (await inventory.read()).fold(
      (value) => value.groups.single,
      (_) => throw StateError('read'),
    );
    final backup = DiscoveredBackup(
      group: group,
      destination: storage.destination,
      storedAt: null,
      content: _content(0),
      scope: secrets.live,
    );
    final result = await ApplyRestoreUsecase(
      labels,
      secrets,
    ).execute(backup, plan, MergeChoices({}));
    final report = result.fold(
      (value) => value,
      (failure) => throw StateError('$failure'),
    );
    expect(report.isPartial, isTrue);
    expect(report.labelsFailure, isA<BackupMetadataStalePlanFailure>());
    expect(report.secrets, isNotNull);
  });

  test('a lost journal deletes nothing it did not record', () async {
    await enable();
    await run();
    final earlier = storage.objects.keys.single;
    // The journal is lost: a new installation of the module, same destination.
    for (final suffix in ['', '-wal', '-shm', '.guard']) {
      final file = File('$path$suffix');
      if (file.existsSync()) file.deleteSync();
    }
    await enable();
    await run();
    expect(storage.objects.keys, hasLength(2));

    expect(
      await repository().configure(
        destination: null,
        groups: {},
        deleteOwnedFiles: true,
      ),
      isA<Ok<void, BackupMetadataFailure>>(),
    );
    expect(storage.objects.keys, [earlier], reason: 'a name is no proof');
  });

  test(
    'an unreadable journal stops every operation without deleting',
    () async {
      await enable();
      await run();
      final bytes = File(path).readAsBytesSync();
      File(path).writeAsBytesSync([...bytes.take(100), ...List.filled(200, 7)]);
      final result = await repository().configure(
        destination: null,
        groups: {},
        deleteOwnedFiles: true,
      );
      expect(result, isA<Err<void, BackupMetadataFailure>>());
      expect(storage.deleted, isEmpty);
      expect(storage.objects, hasLength(1));
    },
  );

  test('without its key the journal is never opened or created', () async {
    final unkeyed = BackupMetadataRepositoryImpl(
      store: BackupMetadataStore(path: path, key: () async => null),
      inventory: inventory,
      labels: labels,
      secrets: secrets,
      codec: const _Codec(),
      storages: [storage],
    );
    expect(
      await unkeyed.run(),
      isA<Err<BackupRunStatus, BackupMetadataFailure>>(),
    );
    expect(File(path).existsSync(), isFalse);
  });

  test('each view keeps its own destination, groups and lineage', () async {
    await enable();
    await run();
    expect(storage.created, 1);

    secrets.reopen('other-view');
    final status = (await repository().status()).fold(
      (value) => value,
      (failure) => throw StateError('$failure'),
    );
    expect(status.destination, isNull, reason: 'no choice made in this view');
    final other = await repository().run();
    expect(
      other.fold((value) => value.groups.single.included, (_) => true),
      isFalse,
    );
    expect(storage.created, 1, reason: 'nothing is published for it');

    await enable();
    await run();
    expect(storage.created, 2);
    final lineages = await Future.wait([
      for (final view in ['scope', 'other-view'])
        BackupMetadataStore(
          path: path,
          key: testJournalKey,
        ).locked((state) async => state.selection.lineage, view: view),
    ]);
    expect(lineages.first, isNot(lineages.last));

    // Turning the second view off, with deletion, leaves the first alone.
    expect(
      await repository().configure(
        destination: null,
        groups: {},
        deleteOwnedFiles: true,
      ),
      isA<Ok<void, BackupMetadataFailure>>(),
    );
    expect(storage.deleted, hasLength(1));
    expect(storage.objects, hasLength(1));
    secrets.reopen('scope');
    expect((await run()).included, isTrue);
  });

  test('a view change during a run publishes nothing', () async {
    await enable();
    labels.onCapture = () => secrets.reopen('other-view');
    final status = await run();
    expect(status.failure, isA<BackupMetadataScopeChangedFailure>());
    expect(storage.created, 0);
  });

  test('restore is bound to the view it was discovered in', () async {
    await enable();
    await run();
    final backup = (await repository().discover(
      storage.destination,
    )).fold((value) => value.single, (failure) => throw StateError('$failure'));
    expect(backup.scope.view, 'scope');
    secrets.reopen('other-view');
    final plan = MergePlan(
      groupId: 'group',
      baseDigest: 'x',
      additions: [],
      unchanged: 0,
      conflicts: [],
      freezes: [],
    );
    expect(
      await PreviewRestoreUsecase(labels).execute(backup),
      isA<Err<MergePlan, BackupMetadataFailure>>().having(
        (error) => error.failure,
        'failure',
        isA<BackupMetadataScopeChangedFailure>(),
      ),
    );
    final applied = await ApplyRestoreUsecase(
      labels,
      secrets,
    ).execute(backup, plan, MergeChoices({}));
    expect(
      applied.fold((_) => null, (failure) => failure),
      isA<BackupMetadataScopeChangedFailure>(),
    );
    expect(secrets.restored, isEmpty);
    expect(labels.applied, 0);
  });

  test('an ambiguous group is neither offered nor applied', () async {
    inventory.ambiguous = true;
    await enable();
    await run();
    final discovered = await repository().discover(storage.destination);
    expect(discovered.fold((value) => value, (_) => null), isEmpty);
    final group = (await inventory.read()).fold(
      (value) => value.groups.single,
      (_) => throw StateError('read'),
    );
    final backup = DiscoveredBackup(
      group: group,
      destination: storage.destination,
      storedAt: null,
      content: _content(0),
      scope: secrets.live,
    );
    expect(
      await PreviewRestoreUsecase(labels).execute(backup),
      isA<Err<MergePlan, BackupMetadataFailure>>(),
    );
  });

  test('applying again completes what an interruption left undone', () async {
    final group = (await inventory.read()).fold(
      (value) => value.groups.single,
      (_) => throw StateError('read'),
    );
    final backup = DiscoveredBackup(
      group: group,
      destination: storage.destination,
      storedAt: null,
      content: _content(0),
      scope: secrets.live,
    );
    final plan = MergePlan(
      groupId: 'group',
      baseDigest: 'x',
      additions: [],
      unchanged: 0,
      conflicts: [],
      freezes: [],
    );
    final usecase = ApplyRestoreUsecase(labels, secrets);
    labels.failApply = true;
    final first = (await usecase.execute(
      backup,
      plan,
      MergeChoices({}),
    )).fold((value) => value, (failure) => throw StateError('$failure'));
    expect(first.isPartial, isTrue);
    expect(first.secrets, isNotNull, reason: 'the Secrets part is done');

    labels.failApply = false;
    final second = (await usecase.execute(
      backup,
      plan,
      MergeChoices({}),
    )).fold((value) => value, (failure) => throw StateError('$failure'));
    expect(second.isPartial, isFalse);
    expect(secrets.restored, hasLength(2), reason: 'idempotent, run again');
  });

  group('a lock and reopening revoke every effect', () {
    test('during the encryption nothing is journaled or uploaded', () async {
      await enable();
      final status = await (() async {
        secrets.onSeal = secrets.reopen;
        final result = await repository().run();
        return result.fold(
          (value) => value.groups.single,
          (failure) => throw StateError('$failure'),
        );
      })();
      expect(status.failure, isA<BackupMetadataScopeChangedFailure>());
      expect(storage.created, 0);
      // The journal holds no intent: a later run starts clean.
      expect((await run()).failure, isNull);
      expect(storage.created, 1);
    });

    test('during the discovery nothing is handed back', () async {
      await enable();
      await run();
      storage.onRead = () async => secrets.reopen();
      final result = await repository().discover(storage.destination);
      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataScopeChangedFailure>(),
      );
    });

    test('during the preview no plan is handed back', () async {
      await enable();
      await run();
      storage.onRead = null;
      final backup = (await repository().discover(storage.destination)).fold(
        (value) => value.single,
        (failure) => throw StateError('$failure'),
      );
      labels
        ..failPreview = false
        ..onPreview = () => secrets.reopen();
      final result = await PreviewRestoreUsecase(labels).execute(backup);
      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataScopeChangedFailure>(),
      );
    });

    test('between the owners the second one is not asked', () async {
      await enable();
      await run();
      final backup = (await repository().discover(storage.destination)).fold(
        (value) => value.single,
        (failure) => throw StateError('$failure'),
      );
      secrets.onRestore = () => secrets.reopen();
      labels.failApply = false;
      final plan = MergePlan(
        groupId: 'group',
        baseDigest: 'x',
        additions: [],
        unchanged: 0,
        conflicts: [],
        freezes: [],
      );
      final result = await ApplyRestoreUsecase(
        labels,
        secrets,
      ).execute(backup, plan, MergeChoices({}));
      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataScopeChangedFailure>(),
      );
      expect(secrets.restored, hasLength(1));
      expect(labels.applied, 0);
    });

    test('before the deletion nothing is removed', () async {
      await enable();
      await run();
      storage.onList = () async => secrets.reopen();
      final result = await repository().configure(
        destination: null,
        groups: {},
        deleteOwnedFiles: true,
      );
      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataScopeChangedFailure>(),
      );
      expect(storage.deleted, isEmpty);
      expect(storage.objects, hasLength(1));
    });
  });

  test(
    'an interrupted turn-on leaves nothing active at the next start',
    () async {
      // The user chose a destination and the account was granted, then the app
      // died before the confirmation: nothing was confirmed.
      expect(
        await repository().configure(
          destination: storage.destination,
          groups: {},
          deleteOwnedFiles: false,
        ),
        isA<Ok>(),
      );
      final restarted = repository();
      final status = (await restarted.status()).fold(
        (value) => value,
        (failure) => throw StateError('$failure'),
      );
      expect(
        status.destination,
        isNull,
        reason: 'a destination without groups is not on',
      );
      expect(
        (await restarted.summary()).fold((v) => v.enabled, (_) => true),
        isFalse,
      );
      expect(storage.created, 0);
    },
  );

  group('a confirmation is bound to the exact choice shown', () {
    Future<BackupConfirmation> stage([
      Set<String> groups = const {'group'},
      bool reselect = true,
    ]) async => (await repository().stage(
      storage.destination,
      groups,
      reselect: reselect,
    )).fold((value) => value, (failure) => throw StateError('$failure'));

    Future<bool> enabled() async => (await repository().summary()).fold(
      (value) => value.enabled,
      (_) => throw StateError('summary'),
    );

    test('the exact confirmation turns it on, once', () async {
      final confirmation = await stage();
      expect(await enabled(), isFalse);
      expect(await repository().include({'group'}, confirmation), isA<Ok>());
      expect(await enabled(), isTrue);
      // Replaying it finds nothing staged any more.
      expect(
        await repository().include({'group'}, confirmation),
        isA<Err<void, BackupMetadataFailure>>(),
      );
    });

    test('a revoked session confirms nothing', () async {
      final confirmation = await stage();
      secrets.reopen();
      expect(
        await repository().include({'group'}, confirmation),
        isA<Err<void, BackupMetadataFailure>>(),
      );
      expect(await enabled(), isFalse);
    });

    test('a different account staged since confirms nothing', () async {
      final confirmation = await stage();
      storage.discoveryAccountId = 'b';
      await stage();
      expect(
        await repository().include({'group'}, confirmation),
        isA<Err<void, BackupMetadataFailure>>(),
      );
      expect(await enabled(), isFalse);
    });

    test(
      'a selection written since, another generation, confirms nothing',
      () async {
        final confirmation = await stage();
        storage.discoveryAccountId = 'b';
        await enable();
        expect(await enabled(), isTrue);
        expect(
          await repository().include({'other'}, confirmation),
          isA<Err<void, BackupMetadataFailure>>(),
        );
        final selected = (await repository().status()).fold(
          (value) => value.groups.single.included,
          (_) => throw StateError('status'),
        );
        expect(selected, isTrue, reason: 'the earlier selection is untouched');
      },
    );

    test(
      'an older confirmation for the same account is refused once replaced',
      () async {
        final first = await stage();
        final second = await stage();
        expect(
          await repository().include({'group'}, first),
          isA<Err<void, BackupMetadataFailure>>(),
          reason: 'the replaced intent must not turn anything on',
        );
        expect(await enabled(), isFalse);
        expect(await repository().include({'group'}, second), isA<Ok>());
        expect(await enabled(), isTrue);
      },
    );

    test(
      'an old confirmation with other groups is refused, shown or replaced',
      () async {
        // Same destination, same account, other groups.
        final first = await stage({'group'});
        final second = await stage({'other'});
        expect(
          await repository().include({'group'}, first),
          isA<Err<void, BackupMetadataFailure>>(),
          reason: 'replaced by the second staging',
        );
        expect(
          await repository().include({'group'}, second),
          isA<Err<void, BackupMetadataFailure>>(),
          reason: 'the groups are not the ones shown',
        );
        expect(await enabled(), isFalse);
        expect(await repository().include({'other'}, second), isA<Ok>());
        expect(await enabled(), isTrue);
      },
    );

    test('a declined intent cannot be confirmed afterwards', () async {
      final confirmation = await stage();
      expect(await repository().discardStaged(confirmation), isA<Ok>());
      expect(
        await repository().include({'group'}, confirmation),
        isA<Err<void, BackupMetadataFailure>>(),
      );
      expect(await enabled(), isFalse);
    });

    test('declining drops the staged destination', () async {
      final confirmation = await stage();
      expect(await repository().discardStaged(confirmation), isA<Ok>());
      final status = (await repository().status()).fold(
        (value) => value,
        (_) => throw StateError('status'),
      );
      expect(status.destination, isNull);
    });
  });

  group('with the real folder storage over a native fake', () {
    late FakeFolderPlatform platform;
    late FolderBackupStorage folder;
    const channel = MethodChannel('com.bullbitcoin.backup_storage/folder');

    BackupMetadataRepositoryImpl folderRepository() =>
        BackupMetadataRepositoryImpl(
          store: BackupMetadataStore(path: path, key: testJournalKey),
          inventory: inventory,
          labels: labels,
          secrets: secrets,
          codec: const _Codec(),
          storages: [folder],
        );

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      platform = FakeFolderPlatform();
      folder = FolderBackupStorage(
        BackupFolderGrantStore(
          BackupMetadataStore(path: path, key: testJournalKey),
        ),
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, platform.invoke);
    });

    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    test('stale folder consent cannot persist a grant, fresh consent backs up every eligible group', () async {
      final repo = folderRepository();
      final backup = BackUpToFolderUsecase(
        repo,
        RunBackupUsecase(repo, secrets),
      );
      final selected = (await folder.selectVaultFolder(writable: true))
          .fold((value) => value, (failure) => throw StateError('$failure'));
      addTearDown(selected.close);
      final offer = (await backup.inspect(selected))
          .fold((value) => value, (failure) => throw StateError('$failure'));
      const name = '2026-12-13_sample_encrypted_vault.json';
      expect(
        await selected.writeVault(name: name, bytes: Uint8List.fromList([1])),
        isA<Ok>(),
      );
      await BackupMetadataStore(path: path, key: testJournalKey).locked(
        (state) async => state.configure(
          destination: BackupDestination.googleDrive,
          account: 'another-account',
          groups: {'group'},
        ),
        view: 'scope',
      );
      expect(
        await backup.execute(offer, selected, afterRun: () async {}),
        isA<Err>(),
      );
      expect(platform.calls, isNot(contains('persistSelection')));
      inventory.extraParents = 1;
      final fresh = (await backup.inspect(selected))
          .fold((value) => value, (failure) => throw StateError('$failure'));
      final result = await backup.execute(
        fresh,
        selected,
        afterRun: () async {},
      );
      expect(
        result.fold((value) => value, (failure) => failure),
        isA<DriveBackupCopiesVerified>(),
      );
      expect(
        platform.calls.where((call) => call == 'pickVaultFolder'),
        hasLength(1),
      );
      expect(
        platform
            .files(platform.tree)
            .keys
            .where((name) => name.endsWith('.bullmeta')),
        hasLength(2),
      );
      expect(platform.files(platform.tree)[name], [1]);
    });

    test('only recorded trees are released, never enumerated', () async {
      final repository = folderRepository();
      final first = (await repository.stage(
        BackupDestination.folder,
        {'group'},
        reselect: true,
      )).fold((value) => value, (failure) => throw StateError('$failure'));
      expect(await repository.include({'group'}, first), isA<Ok>());
      platform.persisted.add('content://other/app/tree');

      platform
        ..tree = 'content://documents/tree/primary%3ABackups'
        ..name = 'Backups';
      final second = (await repository.stage(
        BackupDestination.folder,
        {'group'},
        reselect: true,
      )).fold((value) => value, (failure) => throw StateError('$failure'));
      expect(await repository.include({'group'}, second), isA<Ok>());

      expect(platform.calls, isNot(contains('persisted')));
      expect(platform.persisted, {
        platform.tree,
        'content://other/app/tree',
      }, reason: 'the replaced tree is released, a foreign one never');
    });

    test('stage, confirm and back up writes the folder', () async {
      final repository = folderRepository();
      final staged = await repository.stage(BackupDestination.folder, {
        'group',
      }, reselect: true);
      final confirmation = staged.fold(
        (value) => value,
        (failure) => throw StateError('stage $failure'),
      );
      expect(confirmation.accountName, 'Documents');
      expect(platform.persisted, {platform.tree}, reason: 'pick survives');

      final included = await repository.include({'group'}, confirmation);
      expect(included, isA<Ok<void, BackupMetadataFailure>>());
      expect(platform.persisted, {platform.tree}, reason: 'grant survives');

      final status = (await repository.run()).fold(
        (value) => value,
        (failure) => throw StateError('run $failure'),
      );
      final group = status.groups.single;
      expect(group.failure, isNull, reason: '${group.actionNeeded}');
      expect(platform.files(platform.tree), hasLength(1));
      expect(group.lastDurableBackup, isNotNull);
    });
  });

  group(
    'a pick is bound to its confirmation and settled after the journal',
    () {
      Future<BackupConfirmation> stage({required bool reselect}) async =>
          (await repository().stage(
            storage.destination,
            {'group'},
            reselect: reselect,
          )).fold((value) => value, (failure) => throw StateError('$failure'));

      test(
        'a stale pending pick is not promoted by a wallet-only edit',
        () async {
          await enable();
          storage.leavePending('scope', 'b');

          final confirmation = await stage(reselect: false);
          expect(confirmation.pick, isNull, reason: 'the grant was reused');
          expect(
            storage.pendingPick('scope'),
            isNull,
            reason: 'stale pick dropped',
          );
          expect(
            await repository().include({'group'}, confirmation),
            isA<Ok<void, BackupMetadataFailure>>(),
          );
          expect(storage.commits, 1, reason: 'only the first setup promoted');
          expect(storage.accountOf('scope'), 'a');
          expect((await run()).failure, isNull);
        },
      );

      test(
        'a replaced confirmation cannot promote or drop the newer pick',
        () async {
          await enable();
          storage.discoveryAccountId = 'b';
          final older = await stage(reselect: true);
          final newer = await stage(reselect: true);
          expect(older.pick, isNot(newer.pick));

          expect(
            await repository().include({'group'}, older),
            isA<Err<void, BackupMetadataFailure>>(),
          );
          expect(storage.pendingPick('scope'), newer.pick);
          expect(await repository().include({'group'}, newer), isA<Ok>());
          expect(storage.accountOf('scope'), 'b');
        },
      );

      test(
        'a confirmation refused for its session drops its own pick',
        () async {
          await enable();
          storage.discoveryAccountId = 'b';
          final confirmation = await stage(reselect: true);
          secrets.reopen();

          expect(
            await repository().include({'group'}, confirmation),
            isA<Err<void, BackupMetadataFailure>>(),
          );
          expect(storage.pendingPick('scope'), isNull);
          expect(storage.accountOf('scope'), 'a');
        },
      );

      test(
        'the old grant is released only after the journal selects the new',
        () async {
          await enable();
          storage.discoveryAccountId = 'b';
          final confirmation = await stage(reselect: true);
          final reconciles = storage.reconciles;

          expect(
            await repository().include({'group'}, confirmation),
            isA<Ok>(),
          );
          expect(storage.accountOf('scope'), 'b');
          expect(storage.rollbacks, 0);
          expect(storage.reconciles, greaterThan(reconciles));
          expect((await run()).failure, isNull);
        },
      );

      test(
        'a session lost between the promotion and the journal rolls back',
        () async {
          await enable();
          storage.discoveryAccountId = 'b';
          final confirmation = await stage(reselect: true);
          storage.onCommit = () async => secrets.reopen();

          final result = await repository().include({'group'}, confirmation);
          expect(
            result.fold((_) => null, (failure) => failure),
            isA<BackupMetadataScopeChangedFailure>(),
          );
          expect(storage.rollbacks, 1);
          expect(storage.accountOf('scope'), 'a');
          storage.onCommit = null;
          expect((await run()).failure, isNull);
          expect(
            (await repository().summary()).fold((v) => v.enabled, (_) => false),
            isTrue,
          );
        },
      );

      test(
        'the next run settles a promotion the journal never recorded',
        () async {
          await enable();
          storage.leavePending('scope', 'b');
          expect(
            await storage.commitAuthorization(
              scope: 'scope',
              pick: storage.pendingPick('scope') ?? '',
            ),
            isA<Ok>(),
          );
          expect(storage.accountOf('scope'), 'b', reason: 'interrupted here');

          final status = await run();
          expect(storage.rollbacks, 1);
          expect(storage.accountOf('scope'), 'a');
          expect(status.failure, isNull);
        },
      );

      test(
        'restore discovery does not hold the journal while the user picks',
        () async {
          await enable();
          final picking = Completer<void>();
          storage.onDiscover = () => picking.future;
          final discovery = repository().discover(storage.destination);
          await Future<void>.delayed(const Duration(milliseconds: 200));

          expect(
            await repository().summary().timeout(const Duration(seconds: 5)),
            isA<Ok>(),
          );
          picking.complete();
          expect(await discovery, isA<Ok>());
        },
      );

      test('a wallet edit never opens the picker, whatever failed', () async {
        await enable();
        expect(storage.interactiveAuthorizations, 1);

        storage.failAuthorize = const BackupStorageUnavailableFailure();
        final transient = await repository().stage(storage.destination, {
          'group',
        }, reselect: false);
        expect(
          transient,
          isA<Err<BackupConfirmation, BackupMetadataFailure>>(),
        );
        expect(storage.interactiveAuthorizations, 1);

        for (final failure in [
          const BackupStorageAuthorizationRequiredFailure(),
          const BackupStoragePermissionRevokedFailure(),
        ]) {
          storage.failAuthorize = failure;
          final before = storage.interactiveAuthorizations;
          final lost = await repository().stage(storage.destination, {
            'group',
          }, reselect: false);
          expect(
            lost.fold((_) => null, (failure) => failure),
            isA<BackupMetadataAccessLostFailure>(),
          );
          expect(storage.interactiveAuthorizations, before);
        }
      });

      test('a confirmation stays valid however long it is open', () async {
        await enable();
        storage.discoveryAccountId = 'b';
        final confirmation = await stage(reselect: true);

        // The app resumes, runs and reads its status while the dialog is open:
        // nothing reconciled drops the pick its staged intent refers to.
        expect((await run()).failure, isNull);
        expect(await repository().status(), isA<Ok>());
        expect(storage.pendingPick('scope'), confirmation.pick);

        expect(await repository().include({'group'}, confirmation), isA<Ok>());
        expect(storage.accountOf('scope'), 'b');
      });

      test('an interrupted first setup with no selection is cleaned', () async {
        storage.leavePending('scope', 'b');
        expect(storage.pendingPick('scope'), isNotNull);

        expect(await repository().status(), isA<Ok>());
        expect(storage.pendingPick('scope'), isNull);
        expect(storage.dropped, 1);
      });

      test(
        'declining a replaced confirmation spares the newer intent',
        () async {
          await enable();
          storage.discoveryAccountId = 'b';
          final older = await stage(reselect: true);
          final newer = await stage(reselect: true);

          expect(await repository().discardStaged(older), isA<Ok>());
          expect(storage.pendingPick('scope'), newer.pick);
          expect(await repository().include({'group'}, newer), isA<Ok>());
          expect(storage.accountOf('scope'), 'b');
        },
      );

      test(
        'declining a stale wallet-only confirmation drops nothing',
        () async {
          await enable();
          final reused = await stage(reselect: false);
          expect(reused.pick, isNull);
          storage.discoveryAccountId = 'b';
          final newer = await stage(reselect: true);

          expect(await repository().discardStaged(reused), isA<Ok>());
          expect(storage.pendingPick('scope'), newer.pick);
          expect(storage.discards, 0);
          expect(await repository().include({'group'}, newer), isA<Ok>());
        },
      );

      test(
        'a stale wallet-only confirmation never drops a newer pick',
        () async {
          await enable();
          final reused = await stage(reselect: false);
          storage.discoveryAccountId = 'b';
          final newer = await stage(reselect: true);

          expect(
            await repository().include({'group'}, reused),
            isA<Err<void, BackupMetadataFailure>>(),
          );
          expect(storage.pendingPick('scope'), newer.pick);
          expect(await repository().include({'group'}, newer), isA<Ok>());
          expect(storage.accountOf('scope'), 'b');
        },
      );

      test(
        'a repeated failure is logged once and again after a recovery',
        () async {
          await enable();
          final messages = <String>[];
          final subscription = log.logger.logger.onRecord.listen(
            (record) => messages.add(
              record.message.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), ''),
            ),
          );
          addTearDown(subscription.cancel);
          final shared = repository();
          Future<void> runOnce() async =>
              (await shared.run()).fold((_) {}, (_) {});

          storage.failAfterCreate = true;
          await runOnce();
          await runOnce();
          await runOnce();
          storage.failAfterCreate = false;
          storage.objects.clear();
          await runOnce();
          storage.failAfterCreate = true;
          inventory.descriptor = 'another descriptor';
          await runOnce();
          await Future<void>.delayed(Duration.zero);

          expect(
            messages.where((m) => m.startsWith('backup_metadata.run.failed')),
            hasLength(2),
            reason: 'once per episode, not once per run',
          );
        },
      );
    },
  );

  group('two engines on the same journal', () {
    BackupMetadataRepositoryImpl engine({DateTime Function()? now}) =>
        BackupMetadataRepositoryImpl(
          store: BackupMetadataStore(path: path, key: testJournalKey),
          inventory: inventory,
          labels: labels,
          secrets: secrets,
          codec: const _Codec(),
          storages: [storage],
          now: now,
        );

    BackupConfirmation confirmed(
      Result<BackupConfirmation, BackupMetadataFailure> result,
    ) => result.fold(
      (value) => value,
      (failure) => throw StateError('$failure'),
    );

    test(
      'a pick being staged by one is never reconciled away by the other',
      () async {
        await enable();
        storage.discoveryAccountId = 'b';
        final picked = Completer<void>();
        final resume = Completer<void>();
        storage.onPicked = () async {
          picked.complete();
          await resume.future;
        };
        final first = engine();
        final second = engine();

        final staging = first.stage(storage.destination, {
          'group',
        }, reselect: true);
        await picked.future;
        expect(storage.hasPending('scope'), isTrue);

        // The other engine reads the status while the pick is not yet in the
        // journal: it must leave the pick alone.
        expect(await second.status(), isA<Ok>());
        expect(await second.run(), isA<Ok>());
        expect(storage.hasPending('scope'), isTrue);
        expect(storage.dropped, 0);

        resume.complete();
        final confirmation = confirmed(await staging);
        expect(await second.status(), isA<Ok>());
        expect(storage.hasPending('scope'), isTrue, reason: 'staged by now');
        expect(await first.include({'group'}, confirmation), isA<Ok>());
        expect(storage.accountOf('scope'), 'b');
        expect(storage.commits, 2);
      },
    );

    test(
      'the protection is bounded: an old mark no longer holds a pick',
      () async {
        await enable();
        storage.discoveryAccountId = 'b';
        final picked = Completer<void>();
        final resume = Completer<void>();
        storage.onPicked = () async {
          picked.complete();
          await resume.future;
        };
        final staging = engine().stage(storage.destination, {
          'group',
        }, reselect: true);
        await picked.future;

        // An engine that died after marking never clears it: an hour later the
        // pick is reconciled away like any abandoned one.
        final later = engine(
          now: () => DateTime.now().add(const Duration(hours: 1)),
        );
        expect(await later.status(), isA<Ok>());
        expect(storage.hasPending('scope'), isFalse);

        resume.complete();
        // The pick was reconciled away meanwhile: staging reports it instead of
        // returning a confirmation that cannot succeed.
        final result = await staging;
        expect(
          result.fold((_) => null, (failure) => failure),
          isA<BackupMetadataScopeChangedFailure>(),
        );
        expect(storage.pendingPick('scope'), isNull);
        expect(storage.accountOf('scope'), 'a');
      },
    );

    test('a suspended picker whose mark expired fails as stale', () async {
      await enable();
      storage.discoveryAccountId = 'b';
      var clock = DateTime.now();
      final picked = Completer<void>();
      final resume = Completer<void>();
      storage.onPicked = () async {
        picked.complete();
        await resume.future;
      };
      final staging = engine(now: () => clock)
          .stage(storage.destination, {'group'}, reselect: true);
      await picked.future;

      // The device slept past the window; nobody reconciled the pick, but the
      // protection is over, so the choice cannot be trusted.
      clock = clock.add(const Duration(minutes: 30));
      resume.complete();
      final result = await staging;
      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataScopeChangedFailure>(),
      );
      expect(
        storage.pendingPick('scope'),
        isNull,
        reason: 'its pick is dropped',
      );
      expect(storage.accountOf('scope'), 'a');

      // Picking again works.
      storage.onPicked = null;
      expect(
        await engine().stage(storage.destination, {'group'}, reselect: true),
        isA<Ok>(),
      );
    });

    test(
      'a second engine cannot start a pick while the first one is picking',
      () async {
        await enable();
        storage.discoveryAccountId = 'b';
        final picked = Completer<void>();
        final resume = Completer<void>();
        storage.onPicked = () async {
          picked.complete();
          await resume.future;
        };
        final first = engine();
        final second = engine();
        final staging = first.stage(storage.destination, {
          'group',
        }, reselect: true);
        await picked.future;
        final opened = storage.interactiveAuthorizations;

        final refused = await second.stage(storage.destination, {
          'group',
        }, reselect: true);
        expect(
          refused.fold((_) => null, (failure) => failure),
          isA<BackupMetadataPickInProgressFailure>(),
        );
        expect(storage.interactiveAuthorizations, opened, reason: 'no picker');
        // Neither engine's pick was disturbed.
        expect(await second.status(), isA<Ok>());
        expect(storage.hasPending('scope'), isTrue);
        expect(storage.dropped, 0);

        resume.complete();
        final confirmation = confirmed(await staging);
        expect(await first.include({'group'}, confirmation), isA<Ok>());
        expect(storage.accountOf('scope'), 'b');

        // Once the first engine is done its mark is cleared: the second picks.
        storage.onPicked = null;
        storage.discoveryAccountId = 'c';
        expect(
          await second.stage(storage.destination, {'group'}, reselect: true),
          isA<Ok>(),
        );
      },
    );

    test(
      'two engines starting picks at once never both pick unprotected',
      () async {
        await enable();
        storage.discoveryAccountId = 'b';
        final results = await Future.wait([
          engine().stage(storage.destination, {'group'}, reselect: true),
          engine().stage(storage.destination, {'group'}, reselect: true),
        ]);
        final failures = [
          for (final result in results)
            result.fold<BackupMetadataFailure?>((_) => null, (f) => f),
        ];
        // The marks are taken one after the other under the journal guard: the
        // second engine waits for the first to finish or is refused, and no
        // pick is ever dropped meanwhile.
        for (final failure in failures) {
          expect(
            failure == null || failure is BackupMetadataPickInProgressFailure,
            isTrue,
            reason: '$failure',
          );
        }
        expect(failures.whereType<BackupMetadataFailure>().length, lessThan(2));
        expect(storage.dropped, 0);
      },
    );

    test('the engine that picks is not held back by its own mark', () async {
      await enable();
      storage.discoveryAccountId = 'b';
      final picker = engine();
      final confirmation = confirmed(
        await picker.stage(storage.destination, {'group'}, reselect: true),
      );
      expect(confirmation.pick, storage.pendingPick('scope'));
      // Its own settle ran as usual, so the staged pick can be confirmed.
      expect(await picker.status(), isA<Ok>());
      expect(storage.pendingPick('scope'), confirmation.pick);
      expect(await picker.include({'group'}, confirmation), isA<Ok>());
      expect(storage.accountOf('scope'), 'b');
    });

    test('the mark is cleared once the choice is staged or fails', () async {
      await enable();
      final other = engine();
      storage.failInteractive = const BackupStorageCancelledFailure();
      await engine().stage(storage.destination, const {}, reselect: true);
      storage.failInteractive = null;
      storage.leavePending('scope', 'c');
      // A cleared mark lets the other engine reconcile the abandoned pick.
      expect(await other.status(), isA<Ok>());
      expect(storage.hasPending('scope'), isFalse);
    });
  });

  group('authorizing a location before choosing its wallets', () {
    Future<BackupConfirmation> authorize({bool reselect = true}) async =>
        (await repository().stage(
          storage.destination,
          const {},
          reselect: reselect,
        )).fold((value) => value, (failure) => throw StateError('$failure'));

    Future<BackupConfirmation> choose(
      BackupConfirmation authorized,
      Set<String> groups,
    ) async => (await repository().stageGroups(
      authorized,
      groups,
    )).fold((value) => value, (failure) => throw StateError('$failure'));

    Future<BackupSelectionView> summary() async =>
        (await repository().summary()).fold(
          (value) => (value.enabled, value.destination, value.accountName),
          (_) => throw StateError('summary'),
        );

    test(
      'the wallets bind to the same pick and token, confirmed once',
      () async {
        storage.discoveryAccountId = 'b';
        final authorized = await authorize();
        expect(authorized.groups, isEmpty);
        expect(storage.interactiveAuthorizations, 1);
        expect((await summary()).$1, isFalse, reason: 'nothing is on yet');

        final chosen = await choose(authorized, {'group'});
        expect(chosen.token, authorized.token);
        expect(chosen.pick, authorized.pick);
        expect(chosen.groups, {'group'});
        expect(storage.interactiveAuthorizations, 1, reason: 'no second pick');
        expect(storage.commits, 0, reason: 'the pick is not committed yet');

        expect(await repository().include({'group'}, chosen), isA<Ok>());
        expect(storage.commits, 1);
        expect((await summary()).$1, isTrue);
        expect(storage.accountOf('scope'), 'b');
      },
    );

    test('the chosen wallets can change until the user confirms', () async {
      final authorized = await authorize();
      await choose(authorized, {'group'});
      final again = await choose(authorized, {'other'});
      // Confirming wallets that were replaced is refused.
      expect(
        await repository().include({'group'}, again),
        isA<Err<void, BackupMetadataFailure>>(),
      );
    });

    test('the confirmation refuses groups it was not bound to', () async {
      final authorized = await authorize();
      final chosen = await choose(authorized, {'group'});
      expect(
        await repository().include({'group', 'other'}, chosen),
        isA<Err<void, BackupMetadataFailure>>(),
      );
      expect((await summary()).$1, isFalse);
    });

    test(
      'a newer authorization makes the older one stale and drops its pick',
      () async {
        await enable();
        storage.discoveryAccountId = 'b';
        final older = await authorize();
        final newer = await authorize();
        expect(
          await repository().stageGroups(older, {'group'}),
          isA<Err<BackupConfirmation, BackupMetadataFailure>>(),
        );
        expect(storage.pendingPick('scope'), newer.pick);
        final chosen = await choose(newer, {'group'});
        expect(await repository().include({'group'}, chosen), isA<Ok>());
        expect(storage.accountOf('scope'), 'b');
      },
    );

    test('a revoked session binds nothing and drops its own pick', () async {
      await enable();
      storage.discoveryAccountId = 'b';
      final authorized = await authorize();
      secrets.reopen();
      expect(
        await repository().stageGroups(authorized, {'group'}),
        isA<Err<BackupConfirmation, BackupMetadataFailure>>(),
      );
      expect(storage.pendingPick('scope'), isNull);
      expect(storage.accountOf('scope'), 'a');
    });

    test('a declined authorization leaves the working grant alone', () async {
      await enable();
      storage.discoveryAccountId = 'b';
      final authorized = await authorize();
      await choose(authorized, {'group'});
      expect(await repository().discardStaged(authorized), isA<Ok>());
      expect(storage.pendingPick('scope'), isNull);
      expect(storage.accountOf('scope'), 'a');
      expect(
        await repository().include({'group'}, authorized),
        isA<Err<void, BackupMetadataFailure>>(),
      );
    });

    test(
      'a keystore that locks before the binding leaves the pick to the discard',
      () async {
        await enable();
        storage.discoveryAccountId = 'b';
        final authorized = await authorize();
        secrets.lock();

        final bound = await repository().stageGroups(authorized, {'group'});
        expect(
          bound.fold((_) => null, (failure) => failure),
          isA<BackupMetadataNotReadyFailure>(),
        );
        // The failure came before any discard: the pick is still pending.
        expect(storage.pendingPick('scope'), authorized.pick);

        // Once the keystore opens again, the token-checked discard drops it.
        secrets.reopen();
        expect(await repository().discardStaged(authorized), isA<Ok>());
        expect(storage.pendingPick('scope'), isNull);
        expect(storage.accountOf('scope'), 'a');
      },
    );

    test(
      'discarding after the repository already dropped it is harmless',
      () async {
        await enable();
        storage.discoveryAccountId = 'b';
        final authorized = await authorize();
        secrets.reopen();
        expect(
          await repository().stageGroups(authorized, {'group'}),
          isA<Err<BackupConfirmation, BackupMetadataFailure>>(),
        );
        expect(storage.pendingPick('scope'), isNull);
        expect(await repository().discardStaged(authorized), isA<Ok>());
        expect(storage.accountOf('scope'), 'a');
      },
    );

    test('a wallet-only edit stays non-interactive', () async {
      await enable();
      final before = storage.interactiveAuthorizations;
      final confirmation = (await repository().stage(
        storage.destination,
        {'group'},
        reselect: false,
      )).fold((value) => value, (failure) => throw StateError('$failure'));
      expect(storage.interactiveAuthorizations, before);
      expect(confirmation.pick, isNull);
    });
  });

  group('a dismissed authorization is a cancellation', () {
    test(
      'the picker or sign-in that is dismissed is reported as such',
      () async {
        storage.failInteractive = const BackupStorageCancelledFailure();
        final result = await repository().stage(
          storage.destination,
          const {},
          reselect: true,
        );
        expect(
          result.fold((_) => null, (failure) => failure),
          isA<BackupMetadataCancelledFailure>(),
        );
        expect(
          (await repository().summary()).fold((v) => v.enabled, (_) => true),
          isFalse,
        );
      },
    );

    test('any other storage failure stays a plain failure', () async {
      storage.failInteractive = const BackupStorageUnavailableFailure();
      final result = await repository().stage(
        storage.destination,
        const {},
        reselect: true,
      );
      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataUnexpectedFailure>(),
      );
    });
  });

  group('an unreachable storage keeps the last verified copy', () {
    Future<BackupRunStatus> status() async => (await repository().status())
        .fold((value) => value, (failure) => throw StateError('$failure'));

    test(
      'an unavailable storage keeps the time of the verified copy',
      () async {
        await enable();
        final verified = (await run()).lastDurableBackup;
        expect(verified, isNotNull);

        storage.failAuthorize = const BackupStorageUnavailableFailure();
        final group = (await status()).groups.single;
        expect(group.failure, isNotNull);
        expect(group.actionNeeded, BackupActionReason.unavailable);
        expect(group.lastDurableBackup, verified);
        expect(group.pendingChanges, isTrue);
      },
    );

    test('a revoked access keeps it too', () async {
      await enable();
      final verified = (await run()).lastDurableBackup;
      storage.failAuthorize = const BackupStoragePermissionRevokedFailure();
      expect((await status()).groups.single.lastDurableBackup, verified);
    });

    test('a changed account keeps the time of the confirmed one', () async {
      await enable();
      final verified = (await run()).lastDurableBackup;
      storage.accountId = 'b';
      final group = (await status()).groups.single;
      expect(group.actionNeeded, BackupActionReason.accountChanged);
      expect(group.lastDurableBackup, verified);
    });

    test('nothing verified yet stays empty', () async {
      await enable();
      storage.failAuthorize = const BackupStorageUnavailableFailure();
      expect((await status()).groups.single.lastDurableBackup, isNull);
    });
  });

  test('a discovered backup carries the name of its location', () async {
    await enable();
    await run();
    storage.displayName = 'Documents';
    final found = (await repository().discover(storage.destination))
        .fold((value) => value, (failure) => throw StateError('$failure'));
    expect(found, isNotEmpty);
    expect(found.first.locationName, 'Documents');

    storage.displayName = null;
    final unnamed = (await repository().discover(storage.destination))
        .fold((value) => value, (failure) => throw StateError('$failure'));
    expect(unnamed.first.locationName, isNull);
  });

  group('the name of the folder or account is kept with the selection', () {
    Future<BackupSummary> summary() async => (await repository().summary())
        .fold((value) => value, (_) => throw StateError('summary'));

    test(
      'it is saved on confirmation and shown by status and summary',
      () async {
        storage.displayName = 'Documents';
        final confirmation = (await repository().stage(
          storage.destination,
          {'group'},
          reselect: true,
        )).fold((value) => value, (failure) => throw StateError('$failure'));
        expect(confirmation.accountName, 'Documents');
        expect((await summary()).accountName, isNull, reason: 'not confirmed');

        expect(await repository().include({'group'}, confirmation), isA<Ok>());
        expect((await summary()).accountName, 'Documents');
        final status = (await repository().status()).fold(
          (value) => value,
          (_) => throw StateError('status'),
        );
        expect(status.accountName, 'Documents');
      },
    );

    test(
      'a wallet-only edit keeps the saved name when the storage gives none',
      () async {
        storage.displayName = 'Documents';
        await enable();
        storage.displayName = null;
        final confirmation = (await repository().stage(
          storage.destination,
          {'group'},
          reselect: false,
        )).fold((value) => value, (failure) => throw StateError('$failure'));
        expect(confirmation.accountName, 'Documents');
        expect(await repository().include({'group'}, confirmation), isA<Ok>());
        expect((await summary()).accountName, 'Documents');
      },
    );

    test('turning off forgets it', () async {
      storage.displayName = 'Documents';
      await enable();
      expect((await summary()).accountName, 'Documents');
      await repository().configure(
        destination: null,
        groups: const {},
        deleteOwnedFiles: false,
      );
      expect((await summary()).accountName, isNull);
    });

    test(
      'a journal written before the name existed opens without one',
      () async {
        await enable();
        // Remove the columns as an older journal never had them.
        final database = sqlite3.open(path);
        final key = await testJournalKey();
        database.execute("PRAGMA cipher = 'chacha20'");
        database.execute('PRAGMA key = "$key"');
        database.execute('ALTER TABLE selection DROP COLUMN account_name');
        database.execute(
          'ALTER TABLE selection DROP COLUMN pending_account_name',
        );
        database.close();

        final read = await summary();
        expect(read.enabled, isTrue);
        expect(read.accountName, isNull);
      },
    );
  });

  group('a folder pick is confirmed before it replaces the working grant', () {
    Future<Result<BackupConfirmation, BackupMetadataFailure>> stage({
      required bool reselect,
    }) =>
        repository().stage(storage.destination, {'group'}, reselect: reselect);

    test('a declined reselection keeps the first folder working', () async {
      await enable();
      await run();
      expect(storage.commits, 1);

      storage.discoveryAccountId = 'b';
      final staged = await stage(reselect: true);
      expect(staged, isA<Ok>());
      final confirmation = staged.fold(
        (value) => value,
        (failure) => throw StateError('$failure'),
      );
      expect(storage.accountOf('scope'), 'a', reason: 'still unconfirmed');
      expect((await run()).failure, isNull);
      expect(storage.created, 1, reason: 'the first folder keeps backing up');

      expect(await repository().discardStaged(confirmation), isA<Ok>());
      expect(storage.discards, 1);
      expect(storage.hasPending('scope'), isFalse);
      expect(storage.accountOf('scope'), 'a');
      expect((await run()).failure, isNull);
    });

    test('a confirmed reselection replaces it', () async {
      await enable();
      storage.discoveryAccountId = 'b';
      final confirmation = (await stage(reselect: true))
          .fold((value) => value, (failure) => throw StateError('$failure'));
      expect(
        await repository().include({'group'}, confirmation),
        isA<Ok<void, BackupMetadataFailure>>(),
      );
      expect(storage.commits, 2);
      expect(storage.accountOf('scope'), 'b');
      expect((await run()).failure, isNull);
    });

    test('an abandoned pick is dropped when the staging fails', () async {
      await enable();
      storage.discoveryAccountId = 'b';
      storage.onAuthorize = () async => secrets.reopen();
      final result = await stage(reselect: true);
      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataScopeChangedFailure>(),
      );
      expect(storage.discards, 1);
      expect(storage.accountOf('scope'), 'a');
    });

    test('two views keep independent folders', () async {
      await enable();
      secrets.reopen('other');
      storage.discoveryAccountId = 'b';
      await enable();
      expect(storage.accountOf('scope'), 'a');
      expect(storage.accountOf('other'), 'b');

      expect((await run()).failure, isNull);
      secrets.reopen('scope');
      expect((await run()).failure, isNull);
      expect(storage.scopes.toSet(), {'scope', 'other'});
    });

    test('editing the wallets reuses the grant without the picker', () async {
      await enable();
      expect(storage.interactiveAuthorizations, 1);

      final confirmation = (await stage(reselect: false))
          .fold((value) => value, (failure) => throw StateError('$failure'));
      expect(storage.interactiveAuthorizations, 1);
      expect(confirmation.account, 'a');
      expect(
        await repository().include({'group'}, confirmation),
        isA<Ok<void, BackupMetadataFailure>>(),
      );
      expect(storage.interactiveAuthorizations, 1);
      expect(storage.commits, 1);
    });

    test('the picker opens only when the user chooses again', () async {
      expect(await stage(reselect: true), isA<Ok>());
      expect(storage.interactiveAuthorizations, 1);

      await enable();
      expect(storage.interactiveAuthorizations, 2);
      // A changed account is reported to a wallet edit, never picked for it.
      storage.accountId = 'b';
      final lost = await stage(reselect: false);
      expect(
        lost.fold((_) => null, (failure) => failure),
        isA<BackupMetadataAccessLostFailure>(),
      );
      expect(storage.interactiveAuthorizations, 2);
      expect(await stage(reselect: true), isA<Ok>());
      expect(storage.interactiveAuthorizations, 3);
    });

    test('a pending pick does not hold the journal', () async {
      await enable();
      final picking = Completer<void>();
      storage.onAuthorize = () => picking.future;
      final staging = stage(reselect: true);
      await Future<void>.delayed(const Duration(milliseconds: 200));

      final summary = await repository().summary().timeout(
        const Duration(seconds: 5),
      );
      expect(summary, isA<Ok>());
      picking.complete();
      expect(await staging, isA<Ok>());
    });
  });

  test('a failed run logs fixed types and reasons, never user data', () async {
    await enable();
    storage.failAfterCreate = true;
    final messages = <String>[];
    final subscription = log.logger.logger.onRecord.listen(
      (record) => messages.add(
        record.message.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), ''),
      ),
    );
    addTearDown(subscription.cancel);

    final status = await run();
    await Future<void>.delayed(Duration.zero);

    expect(status.actionNeeded, isNotNull);
    expect(messages, [
      'backup_metadata.run.failed failure=BackupMetadataUnexpectedFailure'
          ' reason=unavailable destination=googleDrive'
          ' site=storage storage=BackupStorageUnavailableFailure',
    ]);
  });

  group('revocation reaches the point of effect', () {
    test('after the authorization nothing is selected', () async {
      storage.onAuthorize = () async => secrets.reopen();
      final result = await repository().configure(
        destination: storage.destination,
        groups: {'group'},
        deleteOwnedFiles: false,
      );
      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataScopeChangedFailure>(),
      );
      storage.onAuthorize = null;
      final summary = (await repository().summary()).fold(
        (value) => value,
        (failure) => throw StateError('$failure'),
      );
      expect(summary.enabled, isFalse);
    });

    test('before the deactivation the selection is kept', () async {
      await enable();
      storage.onList = () async => secrets.reopen();
      final result = await repository().configure(
        destination: null,
        groups: {},
        deleteOwnedFiles: true,
      );
      expect(
        result.fold((_) => null, (failure) => failure),
        isA<BackupMetadataScopeChangedFailure>(),
      );
      storage.onList = null;
      final summary = (await repository().summary()).fold(
        (value) => value,
        (failure) => throw StateError('$failure'),
      );
      expect(
        summary.enabled,
        isTrue,
        reason: 'still on: nothing was turned off',
      );
    });

    test('a retired intent is not discarded by a revoked session', () async {
      await enable();
      // An upload whose answer was lost: the intent stays in the journal.
      storage.failAfterCreate = true;
      await run();
      storage.failAfterCreate = false;
      // The object never arrived (or was removed): reconciling would retire
      // the intent, a journal write.
      storage.objects.clear();
      var lists = 0;
      storage.onList = () async {
        if (++lists == 1) secrets.reopen();
      };

      Future<bool> hasIntent() =>
          BackupMetadataStore(path: path, key: testJournalKey).locked((
            state,
          ) async {
            final selection = state.selection;
            final destination = selection.destination;
            final account = selection.account;
            if (destination == null || account == null) return false;
            return state.intent((
                  destination: destination,
                  account: account,
                  group: 'group',
                  lineage: selection.lineage,
                  generation: selection.generation,
                )) !=
                null;
          }, view: secrets.live.view);

      expect(await hasIntent(), isTrue, reason: 'precondition');
      final status = await run();
      expect(status.failure, isA<BackupMetadataScopeChangedFailure>());
      storage.onList = null;
      expect(
        await hasIntent(),
        isTrue,
        reason: 'a revoked session must not retire the intent',
      );
    });

    test(
      'before the acknowledgement of an upload nothing is acknowledged',
      () async {
        await enable();
        var lists = 0;
        // The first listing opens the run; the second one confirms the upload.
        storage.onList = () async {
          if (++lists == 2) secrets.reopen();
        };
        final status = await run();
        expect(status.failure, isA<BackupMetadataScopeChangedFailure>());
        expect(storage.created, 1, reason: 'the upload was admitted before');
        expect(status.lastDurableBackup, isNull);
        storage.onList = null;
        // The next run reconciles the intent instead of sending it again.
        expect((await run()).lastDurableBackup, isNotNull);
        expect(storage.created, 1);
      },
    );
  });

  test(
    'a group with ambiguous descriptors is reported and never published',
    () async {
      inventory.ambiguous = true;
      await enable();
      final status = await run();
      expect(status.failure, isA<BackupMetadataIncompatibleFailure>());
      expect(status.actionNeeded, BackupActionReason.ambiguous);
      expect(storage.created, 0);
      expect(labels.captures, 0, reason: 'its labels are not even read');
    },
  );

  test('S1 queued retry refuses a reopened session', () async {
    await enable();
    final blocked = Completer<void>();
    final release = Completer<void>();
    var listings = 0;
    storage.onList = () async {
      if (++listings == 1) {
        blocked.complete();
        await release.future;
      }
    };
    final shared = repository();
    final usecase = RunBackupUsecase(shared, secrets);
    final first = usecase.execute();
    await blocked.future;
    final retry = usecase.execute();
    await Future<void>.delayed(Duration.zero);
    secrets.reopen('other');
    release.complete();
    await first;
    final result = await retry;
    expect(
      result,
      isA<Err<BackupRunStatus, BackupMetadataFailure>>(),
      reason:
          'a request from the old session must not return the new view status',
    );
    expect(
      (result as Err<BackupRunStatus, BackupMetadataFailure>).failure,
      isA<BackupMetadataScopeChangedFailure>(),
    );
    expect(listings, 1, reason: 'the stale request must not start a run');
  });

  test('a reopened view queues its own run after the stale retry', () async {
    await enable();
    final blocked = Completer<void>();
    final release = Completer<void>();
    var listings = 0;
    storage.onList = () async {
      if (++listings == 1) {
        blocked.complete();
        await release.future;
      }
    };
    final usecase = RunBackupUsecase(repository(), secrets);
    final first = usecase.execute();
    await blocked.future;
    final stale = usecase.execute();
    await Future<void>.delayed(Duration.zero);
    secrets.reopen();
    final reopened = usecase.execute();
    final sameGeneration = usecase.execute();
    await Future<void>.delayed(Duration.zero);
    release.complete();
    await first;
    expect(
      (await stale as Err<BackupRunStatus, BackupMetadataFailure>).failure,
      isA<BackupMetadataScopeChangedFailure>(),
    );
    expect(await reopened, isA<Ok<BackupRunStatus, BackupMetadataFailure>>());
    expect(
      await sameGeneration,
      isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
    );
    expect(storage.created, 1);
  });

  test(
    'R1 retry waits for a trailing run and archives changed labels',
    () async {
      storage = MemoryBackupStorage(destination: BackupDestination.folder);
      await enable();
      final blocked = Completer<void>();
      final release = Completer<void>();
      var listings = 0;
      storage.onList = () async {
        if (++listings == 2) {
          blocked.complete();
          await release.future;
        }
      };
      final shared = BackupMetadataRepositoryImpl(
        store: BackupMetadataStore(
          path: path,
          key: testJournalKey,
          lockTimeout: const Duration(milliseconds: 200),
        ),
        inventory: inventory,
        labels: labels,
        secrets: secrets,
        codec: const _Codec(),
        storages: [storage],
      );
      final usecase = RunBackupUsecase(shared, secrets);
      final changes = StreamController<void>.broadcast();
      addTearDown(changes.close);
      final trigger = BackupMetadataTrigger(
        run: usecase,
        changes: [changes.stream],
        hasJournal: () => true,
        afterRun: () async {},
      );
      addTearDown(trigger.dispose);
      final cubit = BackupMetadataSettingsCubit(
        GetBackupStatusUsecase(shared),
        ConfigureBackupUsecase(shared),
        usecase,
      );
      addTearDown(cubit.close);
      final automatic = trigger.onResumed();
      await blocked.future;
      labels.revision = 1;
      final retry = cubit.backupNow();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      release.complete();
      await automatic;
      await retry;
      expect(cubit.state, isA<BackupMetadataSettingsReady>());
      final retryStatus = (cubit.state as BackupMetadataSettingsReady).status;
      expect(retryStatus.groups.single.failure, isNull);
      expect(retryStatus.groups.single.pendingChanges, isFalse);
      expect(storage.created, 2);
      final last = storage.objects.entries.singleWhere(
        (entry) => entry.key.id == '2',
      );
      final group =
          (await inventory.read() as Ok<BackupInventory, BackupMetadataFailure>)
              .value
              .groups
              .single;
      final decoded = const _Codec().decode(group, last.value);
      expect(
        (decoded as Ok<BackupContent?, BackupMetadataFailure>)
            .value
            ?.labels
            .records
            .single
            .ref,
        '1',
      );
    },
  );

  test('R2 status and summary wait for a blocked run', () async {
    storage = MemoryBackupStorage(destination: BackupDestination.folder);
    await enable();
    final blocked = Completer<void>();
    final release = Completer<void>();
    var listings = 0;
    storage.onList = () async {
      if (++listings == 1) {
        blocked.complete();
        await release.future;
      }
    };
    final shared = BackupMetadataRepositoryImpl(
      store: BackupMetadataStore(
        path: path,
        key: testJournalKey,
        lockTimeout: const Duration(milliseconds: 200),
      ),
      inventory: inventory,
      labels: labels,
      secrets: secrets,
      codec: const _Codec(),
      storages: [storage],
    );
    final running = RunBackupUsecase(shared, secrets).execute();
    await blocked.future;
    final status = shared.status();
    final summary = shared.summary();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    release.complete();
    expect(await running, isA<Ok<BackupRunStatus, BackupMetadataFailure>>());
    expect(
      await status,
      isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
      reason: 'status must not contend with an in-process run',
    );
    expect(
      await summary,
      isA<Ok<BackupSummary, BackupMetadataFailure>>(),
      reason: 'summary must not contend with an in-process run',
    );
  });

  test(
    'R3 journal guard expiry is typed and logged once per episode',
    () async {
      await enable();
      final acquired = Completer<void>();
      final release = Completer<void>();
      final holder = BackupMetadataStore(path: path, key: testJournalKey)
          .locked((_) async {
            acquired.complete();
            await release.future;
          }, view: 'scope');
      await acquired.future;
      final messages = <String>[];
      final subscription = log.logger.logger.onRecord.listen(
        (record) => messages.add(
          record.message.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), ''),
        ),
      );
      addTearDown(subscription.cancel);
      final contender = BackupMetadataRepositoryImpl(
        store: BackupMetadataStore(
          path: path,
          key: testJournalKey,
          lockTimeout: const Duration(milliseconds: 200),
        ),
        inventory: inventory,
        labels: labels,
        secrets: secrets,
        codec: const _Codec(),
        storages: [storage],
      );
      final first = await contender.run();
      final second = await contender.run();
      release.complete();
      await holder;
      expect(
        first.fold(
          (_) => 'success',
          (failure) => failure.runtimeType.toString(),
        ),
        'BackupMetadataBusyFailure',
      );
      expect(
        second.fold(
          (_) => 'success',
          (failure) => failure.runtimeType.toString(),
        ),
        'BackupMetadataBusyFailure',
      );
      expect(
        messages.where((message) => message == 'backup_metadata.run.busy'),
        hasLength(1),
      );
      expect(
        messages.where(
          (message) => message.contains('operation.failed site=guard'),
        ),
        isEmpty,
      );
      expect(await contender.run(), isA<Ok>());
      final acquiredAgain = Completer<void>();
      final releaseAgain = Completer<void>();
      final secondHolder = BackupMetadataStore(path: path, key: testJournalKey)
          .locked((_) async {
            acquiredAgain.complete();
            await releaseAgain.future;
          }, view: 'scope');
      await acquiredAgain.future;
      expect(
        await contender.run(),
        isA<Err<BackupRunStatus, BackupMetadataFailure>>(),
      );
      expect(
        await contender.run(),
        isA<Err<BackupRunStatus, BackupMetadataFailure>>(),
      );
      releaseAgain.complete();
      await secondHolder;
      expect(
        messages.where((message) => message == 'backup_metadata.run.busy'),
        hasLength(2),
      );
    },
  );

  test('a busy retry retains the last verified status', () async {
    await enable();
    final contender = BackupMetadataRepositoryImpl(
      store: BackupMetadataStore(
        path: path,
        key: testJournalKey,
        lockTimeout: const Duration(milliseconds: 200),
      ),
      inventory: inventory,
      labels: labels,
      secrets: secrets,
      codec: const _Codec(),
      storages: [storage],
    );
    expect(await contender.run(), isA<Ok>());
    final cubit = BackupMetadataSettingsCubit(
      GetBackupStatusUsecase(contender),
      ConfigureBackupUsecase(contender),
      RunBackupUsecase(contender, secrets),
    );
    addTearDown(cubit.close);
    await cubit.refresh();
    final previous = (cubit.state as BackupMetadataSettingsReady).status;
    expect(previous.groups.single.lastDurableBackup, isNotNull);
    final acquired = Completer<void>();
    final release = Completer<void>();
    final holder = BackupMetadataStore(path: path, key: testJournalKey).locked((
      _,
    ) async {
      acquired.complete();
      await release.future;
    }, view: 'scope');
    await acquired.future;
    final messages = <String>[];
    final subscription = log.logger.logger.onRecord.listen(
      (record) => messages.add(
        record.message.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), ''),
      ),
    );
    addTearDown(subscription.cancel);
    final first = await contender.run();
    final second = await contender.run();
    await cubit.backupNow();
    final failed = cubit.state as BackupMetadataSettingsFailed;
    expect(failed.failure.runtimeType.toString(), 'BackupMetadataBusyFailure');
    expect(failed.previous, same(previous));
    release.complete();
    await holder;
    expect(
      first.fold((_) => 'success', (failure) => failure.runtimeType.toString()),
      'BackupMetadataBusyFailure',
    );
    expect(
      second.fold(
        (_) => 'success',
        (failure) => failure.runtimeType.toString(),
      ),
      'BackupMetadataBusyFailure',
    );
    expect(
      messages.where((message) => message == 'backup_metadata.run.busy'),
      hasLength(1),
    );
    expect(
      messages.where(
        (message) => message.contains('operation.failed site=guard'),
      ),
      isEmpty,
    );
    expect(await contender.run(), isA<Ok>());
  });

  test('SQLite busy outside guard acquisition remains unexpected', () async {
    final shared = BackupMetadataRepositoryImpl(
      store: BackupMetadataStore(
        path: path,
        key: () async => throw SqliteException(
          extendedResultCode: SqlError.SQLITE_BUSY,
          message: 'database busy',
        ),
        lockTimeout: Duration.zero,
      ),
      inventory: inventory,
      labels: labels,
      secrets: secrets,
      codec: const _Codec(),
      storages: [storage],
    );
    final result = await shared.run();
    expect(
      result.fold((_) => null, (failure) => failure),
      isA<BackupMetadataUnexpectedFailure>(),
    );
  });

  test('separate isolates serialize access to the same state path', () async {
    final acquired = Completer<void>();
    final release = Completer<void>();
    final first = BackupMetadataStore(path: path, key: testJournalKey).locked((
      state,
    ) async {
      acquired.complete();
      await release.future;
      return state.selection.lineage;
    }, view: 'scope');
    await acquired.future;

    final statePath = path;
    final messages = ReceivePort();
    final sender = messages.sendPort;
    final incoming = StreamIterator<dynamic>(messages);
    final contender = _readLineageInIsolate(statePath, sender);
    try {
      expect(await incoming.moveNext(), isTrue);
      expect(incoming.current, 'started');
      // Independently prove the lock rejects a contender while held.
      await expectLater(
        _tryLockInIsolate(statePath),
        throwsA(isA<BackupMetadataGuardBusy>()),
      );
      release.complete();
      expect(await incoming.moveNext(), isTrue);
      expect(incoming.current, 'acquired');
      expect(await contender, await first);
    } finally {
      if (!release.isCompleted) release.complete();
      await contender;
      await first;
      await incoming.cancel();
      messages.close();
    }
  });

  group('an automatic failure announces itself once per incident', () {
    late _Attention attention;

    BackupMetadataRepositoryImpl watched({BackupAttentionPort? port}) =>
        repository(null, const _Codec(), port ?? attention);

    Future<Result<BackupRunStatus, BackupMetadataFailure>> automatic() =>
        watched().run(automatic: true);

    Future<BackupRunStatus> failedAutomatically() async => (await automatic())
        .fold((status) => status, (failure) => throw StateError('$failure'));

    Future<bool> claimed(String view) => BackupMetadataStore(
      path: path,
      key: testJournalKey,
    ).locked((state) async => state.attentionClaimed, view: view);

    setUp(() => attention = _Attention());

    test('repeated failures of one incident announce once', () async {
      await enable();
      storage.failCreate = true;

      final first = await failedAutomatically();
      expect(first.groups.single.failure, isNotNull);
      await failedAutomatically();
      await failedAutomatically();

      expect(attention.announced, hasLength(1));
      expect(await claimed('scope'), isTrue);
    });

    test(
      'an incident keeps its older durable copy and still announces',
      () async {
        await enable();
        await run();
        labels.revision = 1;
        storage.failCreate = true;

        final failed = await failedAutomatically();
        expect(failed.groups.single.lastDurableBackup, isNotNull);
        expect(failed.groups.single.failure, isNotNull);
        expect(attention.announced, hasLength(1));
      },
    );

    test('a manual failure neither announces nor takes the latch', () async {
      await enable();
      storage.failCreate = true;

      expect(
        await watched().run(),
        isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
      );
      await watched().run();
      expect(attention.announced, isEmpty);
      expect(await claimed('scope'), isFalse);

      // The latch was never taken: the next automatic failure announces.
      await failedAutomatically();
      expect(attention.announced, hasLength(1));
    });

    test('a fully successful automatic run rearms', () async {
      await enable();
      storage.failCreate = true;
      await failedAutomatically();
      expect(attention.announced, hasLength(1));

      storage.failCreate = false;
      expect(
        await automatic(),
        isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
      );
      expect(await claimed('scope'), isFalse);

      labels.revision = 1;
      storage.failCreate = true;
      await failedAutomatically();
      expect(attention.announced, hasLength(2));
    });

    test('a fully successful manual run rearms too', () async {
      await enable();
      storage.failCreate = true;
      await failedAutomatically();

      storage.failCreate = false;
      expect(
        await watched().run(),
        isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
      );
      expect(await claimed('scope'), isFalse);

      labels.revision = 1;
      storage.failCreate = true;
      await failedAutomatically();
      expect(attention.announced, hasLength(2));
    });

    test(
      'a session that ends before the rearm keeps the latch claimed',
      () async {
        await enable();
        await run();
        labels.revision = 1;
        await run();
        labels.revision = 2;
        await run();

        labels.revision = 3;
        storage.failCreate = true;
        await failedAutomatically();
        expect(await claimed('scope'), isTrue);
        expect(attention.announced, hasLength(1));

        // The oldest object is gone, so the next run's prune refreshes its
        // listing but has nothing to delete: no session check follows it
        // before the rearm boundary. Lists: start, upload confirmation, prune.
        storage.failCreate = false;
        storage.objects.remove(storage.objects.keys.first);
        labels.revision = 4;
        var listings = 0;
        storage.onList = () async {
          if (++listings == 3) secrets.lock();
        };

        // The run itself succeeds; the rearm boundary then refuses the stale
        // session and the latch stays claimed.
        expect(
          await watched().run(automatic: true),
          isA<Err<BackupRunStatus, BackupMetadataFailure>>(),
        );
        expect(listings, 3, reason: 'the run listed, confirmed, then pruned');
        expect(await claimed('scope'), isTrue);
        expect(attention.announced, hasLength(1));

        // A live session still rearms: the latch above is not stuck.
        secrets.reopen();
        storage.onList = null;
        labels.revision = 5;
        expect(
          await automatic(),
          isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
        );
        expect(await claimed('scope'), isFalse);
      },
    );

    test('a status read neither claims nor rearms', () async {
      await enable();
      storage.failCreate = true;

      expect(
        await watched().status(),
        isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
      );
      expect(attention.announced, isEmpty);
      expect(await claimed('scope'), isFalse);

      await failedAutomatically();
      expect(attention.announced, hasLength(1));

      storage.failCreate = false;
      expect(
        await watched().status(),
        isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
      );
      expect(await claimed('scope'), isTrue);

      labels.revision = 1;
      storage.failCreate = true;
      await failedAutomatically();
      expect(attention.announced, hasLength(1));
    });

    test(
      'a disabled destination and its new configuration change nothing',
      () async {
        await enable();
        storage.failCreate = true;
        await failedAutomatically();
        expect(attention.announced, hasLength(1));

        // Turning the feature off and running again does not rearm.
        expect(
          await repository().configure(
            destination: null,
            groups: const {'group'},
            deleteOwnedFiles: false,
          ),
          isA<Ok<void, BackupMetadataFailure>>(),
        );
        expect(
          await automatic(),
          isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
        );
        expect(await claimed('scope'), isTrue);

        // Turning it on again and failing still announces nothing.
        await enable();
        labels.revision = 1;
        await failedAutomatically();
        expect(attention.announced, hasLength(1));
        expect(await claimed('scope'), isTrue);
      },
    );

    test('one saved group among two does not rearm', () async {
      inventory.extraParents = 1;
      expect(
        await repository().configure(
          destination: storage.destination,
          groups: const {'group', 'extra-0'},
          deleteOwnedFiles: false,
        ),
        isA<Ok<void, BackupMetadataFailure>>(),
      );
      storage.failCreate = true;
      await failedAutomatically();
      expect(attention.announced, hasLength(1));

      // The first group uploads, the second one fails: a partial run keeps the
      // latch claimed.
      storage.onList = () async {
        if (storage.created == 1) storage.failCreate = true;
      };
      storage.failCreate = false;
      labels.revision = 1;
      final partial = await failedAutomatically();
      expect(
        partial.groups.where((group) => group.failure != null),
        hasLength(1),
      );
      expect(storage.created, 1);
      expect(await claimed('scope'), isTrue);

      // Every selected group succeeds: the latch rearms.
      storage.onList = null;
      storage.failCreate = false;
      labels.revision = 2;
      expect(
        await automatic(),
        isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
      );
      expect(await claimed('scope'), isFalse);

      storage.failCreate = true;
      labels.revision = 3;
      await failedAutomatically();
      expect(attention.announced, hasLength(2));
    });

    test(
      'a journal written before the latch opens and keeps working',
      () async {
        await enable();
        final database = sqlite3.open(path);
        final key = await testJournalKey();
        database.execute("PRAGMA cipher = 'chacha20'");
        database.execute('PRAGMA key = "$key"');
        database.execute('ALTER TABLE selection DROP COLUMN attention_claimed');
        database.close();

        storage.failCreate = true;
        await failedAutomatically();
        // Every open re-adds the column; a second run over the already migrated
        // journal still announces nothing new.
        await failedAutomatically();
        expect(attention.announced, hasLength(1));
        expect(await claimed('scope'), isTrue);
      },
    );

    test(
      'a session that ends before the claim never takes the latch',
      () async {
        await enable();
        storage.failCreate = true;
        secrets.onSeal = secrets.lock;

        // A failed group is returned as an Ok status, so the Err can only come
        // from the claim boundary rejecting the stale session after the run.
        expect(
          await automatic(),
          isA<Err<BackupRunStatus, BackupMetadataFailure>>(),
        );
        expect(await claimed('scope'), isFalse);
        expect(attention.announced, isEmpty);

        secrets.reopen();
        await failedAutomatically();
        expect(attention.announced, hasLength(1));
        expect(await claimed('scope'), isTrue);
      },
    );

    test('a failing alert never changes the run or escapes', () async {
      await enable();
      storage.failCreate = true;
      final throwing = _ThrowingAttention();
      final messages = <String>[];
      final subscription = log.logger.logger.onRecord.listen(
        (record) => messages.add(
          record.message.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), ''),
        ),
      );
      addTearDown(subscription.cancel);

      final result = await watched(port: throwing).run(automatic: true);
      final status = result.fold(
        (value) => value,
        (failure) => throw StateError('$failure'),
      );
      expect(status.groups.single.failure, isNotNull);
      expect(throwing.calls, 1);
      await Future<void>.delayed(Duration.zero);
      expect(
        messages.where((message) => message == 'backup_metadata.alert.failed'),
        hasLength(1),
        reason: 'one fixed code, never the port exception',
      );

      // The guard was released before the alert: a later run still works.
      storage.failCreate = false;
      expect(
        await watched(port: throwing).run(automatic: true),
        isA<Ok<BackupRunStatus, BackupMetadataFailure>>(),
      );
    });

    test('the latch belongs to the view that failed', () async {
      await enable();
      storage.failCreate = true;
      await failedAutomatically();
      expect(attention.announced, hasLength(1));

      secrets.reopen('other');
      expect(
        await repository().configure(
          destination: storage.destination,
          groups: const {'group'},
          deleteOwnedFiles: false,
        ),
        isA<Ok<void, BackupMetadataFailure>>(),
      );
      await failedAutomatically();
      expect(attention.announced, hasLength(2));
      expect(await claimed('scope'), isTrue);
      expect(await claimed('other'), isTrue);
    });
  });
}

Future<String> _readLineageInIsolate(String path, SendPort events) =>
    Isolate.run(() async {
      events.send('started');
      final lineage = await BackupMetadataStore(
        path: path,
        key: testJournalKey,
      ).locked((state) async => state.selection.lineage, view: 'scope');
      events.send('acquired');
      return lineage;
    });

Future<void> _tryLockInIsolate(String path) => Isolate.run(
  () => BackupMetadataStore(
    path: path,
    key: testJournalKey,
    lockTimeout: Duration.zero,
  ).locked((_) async {}, view: 'scope'),
);

final class _Inventory implements BackupInventoryPort {
  int extraParents = 0;
  String descriptor = 'first descriptor';
  int calls = 0;
  bool ambiguous = false;
  void Function()? onRead;

  @override
  Future<Result<BackupInventory, BackupMetadataFailure>> read() async {
    calls++;
    onRead?.call();
    return Ok(
      BackupInventory(
        groups: [
          BackupGroup(
            id: 'group',
            secretReference: '01234567',
            displayName: 'Group',
            network: BitcoinNetwork.regtest,
            bitcoinWalletIds: ['wallet'],
            liquidWalletIds: [],
            bitcoinPublicDescriptors: [descriptor],
            seedBackupVerified: true,
            ambiguous: ambiguous,
          ),
          for (var i = 0; i < extraParents; i++)
            BackupGroup(
              id: 'extra-$i',
              secretReference: i.toRadixString(16).padLeft(8, '0'),
              displayName: 'Extra',
              network: BitcoinNetwork.regtest,
              bitcoinWalletIds: ['wallet-$i'],
              liquidWalletIds: [],
              bitcoinPublicDescriptors: ['descriptor-$i'],
              seedBackupVerified: true,
            ),
        ],
        unsupported: [],
      ),
    );
  }
}

final class _Labels implements BackupLabelsPort {
  int revision = 0;
  int skipped = 0;
  int applied = 0;
  int captures = 0;
  bool failApply = true;
  void Function()? onCapture;
  void Function()? onPreview;
  bool failPreview = true;

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  Future<Result<LabelsSnapshot, BackupMetadataFailure>> capture(
    BackupSessionRef session,
    BackupGroup group,
  ) async {
    captures++;
    onCapture?.call();
    return Ok(_snapshot(revision, skipped: skipped));
  }

  @override
  Future<Result<MergePlan, BackupMetadataFailure>> preview(
    BackupSessionRef session,
    BackupGroup group,
    LabelsSnapshot incoming,
  ) async {
    onPreview?.call();
    if (failPreview) return const Err(BackupMetadataUnexpectedFailure());
    return Ok(
      MergePlan(
        groupId: group.id,
        baseDigest: 'base',
        additions: const [],
        unchanged: 0,
        conflicts: const [],
        freezes: const [],
      ),
    );
  }

  @override
  Future<Result<ApplyReport, BackupMetadataFailure>> apply(
    BackupSessionRef session,
    MergePlan plan,
    MergeChoices choices,
  ) async {
    if (failApply) return const Err(BackupMetadataStalePlanFailure());
    applied++;
    return Ok(
      ApplyReport(
        labelsApplied: 0,
        labelsUnchanged: 0,
        labelsRejected: {},
        freezes: {},
      ),
    );
  }
}

final class _Codec implements BackupMetadataCodec {
  const _Codec();

  @override
  Future<Result<PreparedBackup, BackupMetadataFailure>> prepare(
    BackupGroup group,
    BackupContent content,
  ) async {
    final bytes = Uint8List.fromList(
      utf8.encode(
        jsonEncode([
          ...group.bitcoinPublicDescriptors,
          content.labels.records.single.ref,
        ]),
      ),
    );
    return Ok((digest: sha256.convert(bytes).toString(), plaintext: bytes));
  }

  @override
  Result<BackupContent?, BackupMetadataFailure> decode(
    BackupGroup group,
    Uint8List envelope, {
    bool allowUnmatchedAccounts = false,
  }) {
    final data = jsonDecode(utf8.decode(envelope));
    if (data case [final String descriptor, final String revision]
        when group.bitcoinPublicDescriptors.contains(descriptor)) {
      return Ok(_content(int.parse(revision)));
    }
    return const Ok(null);
  }
}

BackupContent _content(int revision) => BackupContent(
  labels: _snapshot(revision),
  wallets: const [],
  derivations: const [],
);

LabelsSnapshot _snapshot(int revision, {int skipped = 0}) => LabelsSnapshot(
  records: [
    BackupLabelRecord(
      chain: BackupLabelChain.bitcoin,
      type: BackupLabelType.tx,
      ref: revision.toString(),
    ),
  ],
  unattributedCount: 0,
  skippedCount: skipped,
);

final class _BrokenCodec implements BackupMetadataCodec {
  const _BrokenCodec();

  @override
  Future<Result<PreparedBackup, BackupMetadataFailure>> prepare(
    BackupGroup group,
    BackupContent content,
  ) => const _Codec().prepare(group, content);

  @override
  Result<BackupContent?, BackupMetadataFailure> decode(
    BackupGroup group,
    Uint8List envelope, {
    bool allowUnmatchedAccounts = false,
  }) {
    final data = utf8.decode(envelope, allowMalformed: true);
    if (data == 'broken') {
      return const Err(BackupMetadataUnexpectedFailure());
    }
    return const _Codec().decode(group, envelope);
  }
}

/// Records the sessions the repository announces, and nothing else.
final class _Attention implements BackupAttentionPort {
  final List<BackupSessionRef> announced = [];

  @override
  Future<void> announce(BackupSessionRef session) async =>
      announced.add(session);
}

/// An alert that fails: the run must keep its result.
final class _ThrowingAttention implements BackupAttentionPort {
  int calls = 0;

  @override
  Future<void> announce(BackupSessionRef session) async {
    calls++;
    throw Exception('alert unavailable');
  }
}
