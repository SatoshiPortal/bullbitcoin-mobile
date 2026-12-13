import 'dart:async';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/src/domain/repositories/backup_metadata_repository.dart';
import 'package:backup_metadata/src/domain/ports/backup_secrets_port.dart';
import 'package:backup_metadata/src/domain/usecases/configure_backup_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/get_backup_status_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/run_backup_usecase.dart';
import 'package:backup_metadata/src/presentation/backup_metadata_settings_cubit.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import '../support/fake_backup_secrets.dart';

final class _Repository implements BackupMetadataRepository {
  final List<String> calls = [];
  Completer<void>? stageGate;
  Completer<void>? stageGroupsGate;
  Completer<void>? discardGate;
  bool failStatus = false;
  bool failInclude = false;
  bool failStageGroups = false;

  /// A failure that answers before anything was dropped, as a locked keystore
  /// or a failing journal does.
  BackupMetadataFailure? stageGroupsFailure;
  BackupMetadataFailure? discardFailure;

  BackupConfirmation confirmation(Set<String> groups) => BackupConfirmation(
    destination: BackupDestination.googleDrive,
    account: 'me@example.test',
    generation: 0,
    session: FakeSession('scope'),
    token: 'token',
    groups: groups,
  );

  BackupRunStatus get _status => const BackupRunStatus(
    destination: null,
    groups: [],
    unsupported: [],
    unattributedCount: 0,
  );

  @override
  Future<Result<BackupRunStatus, BackupMetadataFailure>> status() async {
    calls.add('status');
    if (failStatus) return const Err(BackupMetadataUnexpectedFailure());
    return Ok(_status);
  }

  @override
  Future<Result<BackupRunStatus, BackupMetadataFailure>> run({
    BackupSessionRef? session,
    bool automatic = false,
  }) async {
    calls.add('run');
    return Ok(_status);
  }

  @override
  Future<Result<BackupConfirmation, BackupMetadataFailure>> stage(
    BackupDestination destination,
    Set<String> groups, {
    required bool reselect,
  }) async {
    calls.add('stage');
    await stageGate?.future;
    return Ok(confirmation(groups));
  }

  @override
  Future<Result<BackupConfirmation, BackupMetadataFailure>> stageGroups(
    BackupConfirmation authorized,
    Set<String> groups,
  ) async {
    calls.add('stageGroups');
    await stageGroupsGate?.future;
    final failure = stageGroupsFailure;
    if (failure != null) return Err(failure);
    if (failStageGroups) return const Err(BackupMetadataScopeChangedFailure());
    return Ok(confirmation(groups));
  }

  @override
  Future<Result<void, BackupMetadataFailure>> discardStaged(
    BackupConfirmation confirmation,
  ) async {
    calls.add('discard');
    await discardGate?.future;
    final failure = discardFailure;
    if (failure != null) return Err(failure);
    return const Ok(null);
  }

  @override
  Future<Result<void, BackupMetadataFailure>> include(
    Set<String> groups,
    BackupConfirmation confirmation,
  ) async {
    calls.add('include');
    if (failInclude) return const Err(BackupMetadataScopeChangedFailure());
    return const Ok(null);
  }

  @override
  Future<Result<void, BackupMetadataFailure>> configure({
    required BackupDestination? destination,
    required Set<String> groups,
    required bool deleteOwnedFiles,
  }) async => const Ok(null);

  @override
  Future<Result<List<DiscoveredBackup>, BackupMetadataFailure>> discover(
    BackupDestination destination,
  ) async => const Ok([]);

  @override
  Future<Result<BackupSummary, BackupMetadataFailure>> summary() async =>
      const Ok(BackupSummary.off);

  @override
  BackupHashcoverState? confirmedHashcover(
    BackupRunStatus status,
    BitcoinNetwork network,
  ) => null;

  @override
  Future<Result<BackupHashcoverState?, BackupMetadataFailure>>
  readHashcoverState(BitcoinNetwork network) async => const Ok(null);
}

void main() {
  late _Repository repository;
  late BackupMetadataSettingsCubit cubit;

  setUp(() {
    repository = _Repository();
    cubit = BackupMetadataSettingsCubit(
      GetBackupStatusUsecase(repository),
      ConfigureBackupUsecase(repository),
      RunBackupUsecase(repository, FakeBackupSecrets()),
    );
  });

  tearDown(() => cubit.close());

  test(
    'it is busy while an authorization is pending and refuses another',
    () async {
      final gate = repository.stageGate = Completer<void>();
      final first = cubit.authorize(BackupDestination.googleDrive);
      expect(cubit.isBusy, isTrue);

      await cubit.authorize(BackupDestination.googleDrive);
      expect(repository.calls.where((c) => c == 'stage'), hasLength(1));

      gate.complete();
      await first;
      expect(cubit.isBusy, isFalse);
      expect(cubit.state, isA<BackupMetadataSettingsAuthorized>());
    },
  );

  test(
    'a decline made while the choice is being staged waits and drops it',
    () async {
      final gate = repository.stageGate = Completer<void>();
      final staging = cubit.authorize(BackupDestination.googleDrive);
      final declined = cubit.decline();
      await Future<void>.delayed(Duration.zero);
      expect(repository.calls, isNot(contains('discard')));

      gate.complete();
      await Future.wait([staging, declined]);
      expect(repository.calls, contains('discard'));
      expect(cubit.state, isA<BackupMetadataSettingsReady>());
    },
  );

  test(
    'a decline made while the wallets are being bound drops the pick',
    () async {
      await cubit.authorize(BackupDestination.googleDrive);
      final gate = repository.stageGroupsGate = Completer<void>();
      final binding = cubit.chooseWallets({'g'});
      final declined = cubit.decline();
      await Future<void>.delayed(Duration.zero);
      expect(repository.calls, isNot(contains('discard')));

      gate.complete();
      await Future.wait([binding, declined]);
      expect(repository.calls.where((c) => c == 'discard'), hasLength(1));
      expect(cubit.state, isA<BackupMetadataSettingsReady>());
    },
  );

  test('a failed status read after staging drops the staged choice', () async {
    repository.failStatus = true;
    await cubit.authorize(BackupDestination.googleDrive);
    expect(
      repository.calls,
      containsAllInOrder(['stage', 'status', 'discard']),
    );
    expect(cubit.state, isA<BackupMetadataSettingsFailed>());

    // Nothing is left to decline.
    repository.calls.clear();
    await cubit.decline();
    expect(repository.calls, isNot(contains('discard')));
  });

  test('a decline after the discard has nothing left to drop', () async {
    await cubit.authorize(BackupDestination.googleDrive);
    final gate = repository.discardGate = Completer<void>();
    final first = cubit.decline();
    gate.complete();
    await first;
    expect(repository.calls.where((c) => c == 'discard'), hasLength(1));
    await cubit.decline();
    expect(repository.calls.where((c) => c == 'discard'), hasLength(1));
  });

  test('a binding that failed before any discard keeps the choice', () async {
    await cubit.authorize(BackupDestination.googleDrive);
    repository.stageGroupsFailure = const BackupMetadataNotReadyFailure();
    await cubit.chooseWallets({'g'});
    expect(cubit.state, isA<BackupMetadataSettingsFailed>());
    expect(cubit.hasStaged, isTrue);
    expect(repository.calls, isNot(contains('discard')));

    // Retrying works once the keystore answers again.
    repository.stageGroupsFailure = null;
    await cubit.chooseWallets({'g'});
    expect(cubit.state, isA<BackupMetadataSettingsConfirming>());
    expect(repository.calls.where((c) => c == 'stageGroups'), hasLength(2));
  });

  test(
    'leaving after a failed binding drops the choice by its token',
    () async {
      await cubit.authorize(BackupDestination.googleDrive);
      repository.stageGroupsFailure = const BackupMetadataNotReadyFailure();
      await cubit.chooseWallets({'g'});

      await cubit.decline();
      expect(repository.calls.where((c) => c == 'discard'), hasLength(1));
      expect(cubit.hasStaged, isFalse);
      expect(cubit.state, isA<BackupMetadataSettingsReady>());
      // Nothing is left, so a second decline drops nothing more.
      await cubit.decline();
      expect(repository.calls.where((c) => c == 'discard'), hasLength(1));
    },
  );

  test(
    'a stale binding is also cleaned up by the discard, harmlessly',
    () async {
      await cubit.authorize(BackupDestination.googleDrive);
      repository.failStageGroups = true;
      await cubit.chooseWallets({'g'});
      expect(cubit.state, isA<BackupMetadataSettingsFailed>());
      expect(cubit.hasStaged, isTrue);

      await cubit.decline();
      expect(repository.calls, contains('discard'));
      expect(cubit.hasStaged, isFalse);
    },
  );

  test('a discard that fails keeps the handle until it succeeds', () async {
    await cubit.authorize(BackupDestination.googleDrive);
    repository.discardFailure = const BackupMetadataNotReadyFailure();

    await cubit.decline();
    expect(cubit.state, isA<BackupMetadataSettingsFailed>());
    expect(cubit.hasStaged, isTrue);

    await cubit.decline();
    expect(cubit.hasStaged, isTrue);
    expect(repository.calls.where((c) => c == 'discard'), hasLength(2));

    repository.discardFailure = null;
    await cubit.decline();
    expect(cubit.hasStaged, isFalse);
    expect(cubit.state, isA<BackupMetadataSettingsReady>());
    expect(repository.calls.where((c) => c == 'discard'), hasLength(3));
  });

  test('a refused confirmation is cleaned up instead of lingering', () async {
    await cubit.authorize(BackupDestination.googleDrive);
    await cubit.chooseWallets({'g'});
    repository.failInclude = true;
    await cubit.confirm();
    expect(repository.calls, containsAllInOrder(['include', 'discard']));
    expect(cubit.state, isA<BackupMetadataSettingsFailed>());
  });

  test('a confirmed choice is not discarded afterwards', () async {
    await cubit.authorize(BackupDestination.googleDrive);
    await cubit.chooseWallets({'g'});
    await cubit.confirm();
    repository.calls.clear();
    await cubit.decline();
    expect(repository.calls, isNot(contains('discard')));
  });
}
