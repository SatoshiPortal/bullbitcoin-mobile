import 'dart:async';

import 'package:backup_metadata/setup.dart';
import 'package:backup_metadata/src/data/data_backup_availability.dart';
import 'package:backup_metadata/src/data/data_backup_flag_repository.dart';
import 'package:backup_metadata/src/domain/usecases/read_data_backup_flag_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/set_data_backup_flag_usecase.dart';
import 'package:backup_metadata/src/domain/backup_metadata_failure.dart';
import 'package:backup_metadata/src/domain/entities/backup_status.dart';
import 'package:backup_metadata/src/domain/repositories/backup_metadata_repository.dart';
import 'package:backup_metadata/src/domain/usecases/run_backup_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'support/fake_backup_secrets.dart';

final class _Repository extends Fake implements BackupMetadataRepository {
  final List<Completer<void>> gates = [];
  final List<bool> intents = [];
  final List<bool> remoteChecks = [];
  int runs = 0;

  @override
  Future<Result<BackupRunStatus, BackupMetadataFailure>> run({
    BackupSessionRef? session,
    bool automatic = false,
    bool verifyRemote = false,
  }) async {
    final started = ++runs;
    intents.add(automatic);
    remoteChecks.add(verifyRemote);
    final gate = Completer<void>();
    gates.add(gate);
    await gate.future;
    return Ok(
      BackupRunStatus(
        destination: null,
        groups: [],
        unsupported: [],
        unattributedCount: started,
      ),
    );
  }
}

void main() {
  late _Repository repository;
  late StreamController<void> labels;
  late StreamController<void> wallets;
  late StreamController<void> bip85;
  late BackupMetadataTrigger trigger;
  var afterRuns = 0;
  late FakeBackupSecrets secrets;

  setUp(() {
    repository = _Repository();
    secrets = FakeBackupSecrets();
    labels = StreamController<void>.broadcast();
    wallets = StreamController<void>.broadcast();
    bip85 = StreamController<void>.broadcast();
    afterRuns = 0;
    trigger = BackupMetadataTrigger(
      run: RunBackupUsecase(repository, secrets),
      changes: [labels.stream, wallets.stream, bip85.stream],
      hasJournal: () => true,
      afterRun: () async => afterRuns++,
      debounce: const Duration(milliseconds: 10),
    )..start();
  });

  tearDown(() async {
    await trigger.dispose();
    await labels.close();
    await wallets.close();
    await bip85.close();
  });

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  test(
    'a configured backup keeps running while data backup is hidden',
    () async {
      final developer = StreamController<bool>.broadcast();
      final flag = DataBackupFlagRepository(
        BackupMetadataStore(path: '/nonexistent/journal', key: testJournalKey),
      );
      final availability = DataBackupAvailability(
        ReadDataBackupFlagUsecase(flag),
        SetDataBackupFlagUsecase(flag),
        developerOptions: false,
        developerOptionsChanges: developer.stream,
      );
      addTearDown(() async {
        await availability.dispose();
        await developer.close();
      });
      expect(availability.listenable.value, isFalse);

      labels.add(null);
      await settle();
      expect(repository.runs, 1);
      repository.gates.first.complete();
      await settle();
      expect(afterRuns, 1);
    },
  );

  test('a change during a run triggers exactly one trailing run', () async {
    final first = trigger.onResumed();
    await settle();
    expect(repository.runs, 1);

    labels.add(null);
    await settle();
    final resumed = trigger.onResumed();
    labels.add(null);
    await settle();
    expect(repository.runs, 1, reason: 'the run in progress is not doubled');

    repository.gates.first.complete();
    await settle();
    expect(repository.runs, 2, reason: 'one run follows the changes');
    repository.gates.last.complete();
    await first;
    await resumed;
    await settle();
    expect(repository.runs, 2);
    expect(afterRuns, 2);
  });

  test('several sources inside one debounce run once', () async {
    labels.add(null);
    wallets.add(null);
    bip85.add(null);
    wallets.add(null);
    await settle();
    expect(repository.runs, 1, reason: 'one debounce serves every source');
    repository.gates.single.complete();
    await settle();
    expect(repository.runs, 1);
  });

  test('a change on another source during a run follows once', () async {
    final first = trigger.onResumed();
    await settle();
    expect(repository.runs, 1);

    labels.add(null);
    wallets.add(null);
    await settle();
    expect(
      repository.runs,
      1,
      reason: 'the run in progress absorbs the change',
    );

    repository.gates.first.complete();
    await settle();
    expect(repository.runs, 2, reason: 'exactly one trailing run');
    repository.gates.last.complete();
    await first;
    await settle();
    expect(repository.runs, 2);
    expect(afterRuns, 2);
  });

  test('a resume cancels the debounce it makes redundant', () async {
    labels.add(null);
    wallets.add(null);
    await pumpEventQueue();
    final resumed = trigger.onResumed();
    await settle();
    expect(repository.runs, 1);
    repository.gates.single.complete();
    await resumed;
    await settle();
    expect(repository.runs, 1, reason: 'the cancelled debounce never fires');
    expect(afterRuns, 1);
  });

  test('disposing releases every source', () async {
    await trigger.dispose();
    labels.add(null);
    wallets.add(null);
    bip85.add(null);
    await settle();
    expect(repository.runs, 0);
  });

  test('each caller receives the next run started after its call', () async {
    final run = RunBackupUsecase(repository, secrets);
    final first = run.execute();
    final second = run.execute();
    final sameTrailing = run.execute();
    await settle();
    repository.gates[0].complete();
    await settle();
    expect(repository.runs, 2);
    final third = run.execute();
    repository.gates[1].complete();
    await settle();
    expect(repository.runs, 3);
    repository.gates[2].complete();
    for (final (result, expected) in [
      (await first, 1),
      (await second, 2),
      (await sameTrailing, 2),
      (await third, 3),
    ]) {
      expect(
        result.fold((status) => status.unattributedCount, (_) => -1),
        expected,
      );
    }
  });

  test('without a change there is no trailing run', () async {
    final first = trigger.onResumed();
    await settle();
    repository.gates.single.complete();
    await first;
    expect(repository.runs, 1);
  });

  test(
    'a mixed run keeps automatic alerts and verifies remotely in both orders',
    () async {
      final run = RunBackupUsecase(repository, secrets);

      // A manual run is in progress, then a manual caller queues a run and an
      // automatic one joins it.
      final first = run.execute();
      final manual = run.execute();
      final automatic = run.execute(automatic: true);
      await settle();
      repository.gates[0].complete();
      await settle();
      expect(repository.intents, [false, true]);
      expect(repository.remoteChecks, [true, true]);
      repository.gates[1].complete();
      await first;
      await manual;
      await automatic;

      // The automatic caller queued the run, a manual one joins it, and another
      // automatic one joins them both.
      final autoFirst = run.execute(automatic: true);
      final queued = run.execute(automatic: true);
      final joined = run.execute();
      await settle();
      repository.gates[2].complete();
      await settle();
      expect(repository.intents, [false, true, true, true]);
      expect(repository.remoteChecks, [true, true, false, true]);
      repository.gates[3].complete();
      await autoFirst;
      await queued;
      await joined;
    },
  );

  test('a call without a journal runs nothing', () async {
    final quiet = BackupMetadataTrigger(
      run: RunBackupUsecase(repository, secrets),
      changes: [labels.stream],
      hasJournal: () => false,
      afterRun: () async {},
    );
    await quiet.onResumed();
    expect(repository.runs, 0);
  });
}
