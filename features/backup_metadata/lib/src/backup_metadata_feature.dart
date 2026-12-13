import 'dart:async';
import 'dart:io';

import 'package:backup_storage/backup_storage.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:labels/labels.dart' show Labels;
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart' show MetadataBackupInventory;
import 'package:secrets/secrets.dart' show Secrets;
import 'package:secrets/storage.dart' show SecretsInventory;
import 'package:silent/metadata.dart';

import '../generated/l10n/backup_metadata_localizations.dart';
import 'backup_metadata_locator.dart';
import 'data/backup_folder_grant_store.dart';
import 'data/backup_metadata_store.dart';
import 'data/local_backup_attention.dart';
import 'data/seed_backup_metadata_codec.dart';
import 'data/metadata_backup_inventory.dart' as data;
import 'data/metadata_backup_labels.dart';
import 'data/metadata_backup_secrets.dart';
import 'domain/backup_metadata_failure.dart';
import 'domain/entities/backup_content.dart';
import 'domain/entities/backup_status.dart';
import 'domain/entities/backup_summary.dart';
import 'domain/ports/backup_hashcover_source.dart';
import 'domain/repositories/backup_metadata_repository.dart';
import 'domain/usecases/get_backup_summary_usecase.dart';
import 'domain/usecases/run_backup_usecase.dart';
import 'presentation/backup_metadata_restore_cubit.dart';
import 'presentation/backup_metadata_settings_cubit.dart';
import 'backup_metadata_flow.dart';
import 'backup_metadata_summary.dart';

/// Runs a backup in the foreground when the user has turned the feature on.
///
/// Every change source — labels, the wallet catalogue, the BIP85 registry and
/// the Silent Payments setup — shares one debounce and one run: a resume runs
/// at once. Until the user has chosen a destination, a run touches nothing
/// outside the app.
final class BackupMetadataTrigger {
  final RunBackupUsecase _run;
  final List<Stream<void>> _sources;
  final Duration _debounce;
  final bool Function() _hasJournal;
  final Future<void> Function() _afterRun;
  final List<StreamSubscription<void>> _subscriptions = [];
  Timer? _timer;

  BackupMetadataTrigger({
    required this._run,
    required Iterable<Stream<void>> changes,
    required this._hasJournal,
    required this._afterRun,
    this._debounce = const Duration(seconds: 5),
  }) : _sources = List.unmodifiable(changes);

  void start() {
    // One subscription per source, and one timer for all of them: a burst
    // across sources coalesces into a single run.
    if (_subscriptions.isNotEmpty) return;
    for (final source in _sources) {
      _subscriptions.add(source.listen((_) => _schedule()));
    }
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(_debounce, () => unawaited(onResumed()));
  }

  /// Cancels any pending debounce timer so a caller running immediately does
  /// not trigger a duplicate run afterwards.
  void cancelPendingDebounce() {
    _timer?.cancel();
    _timer = null;
  }

  /// Also the entry point for a resume; safe to call at any time. A pending
  /// debounce is cancelled first, so a resume never runs twice for a change it
  /// already covers. A call made while a run is in progress is not lost:
  /// exactly one more run follows it, whatever the number of calls, so a change
  /// made mid-run is backed up.
  Future<void> onResumed() async {
    _timer?.cancel();
    _timer = null;
    // The journal exists only once the user opened the feature: before that
    // nothing is read, created or sent.
    if (!_hasJournal()) return;
    // Every source of this trigger is an automatic run: a failure may announce
    // itself once, while a "Back up now" the user asked for never does.
    await _run.execute(afterRun: _afterRun, automatic: true);
  }

  Future<void> dispose() async {
    _timer?.cancel();
    _timer = null;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
  }
}

/// The data backup feature: composition, page and foreground trigger.
final class BackupMetadataFeature {
  final GetIt _locator;
  final List<BackupDestination> _destinations;
  final BackupMetadataTrigger trigger;
  final GetBackupSummaryUsecase _summary;
  final RunBackupUsecase _run;
  final BackupMetadataRepository _repository;
  final BackupHashcoverSource? _hashcover;
  final Duration _confirmTimeout;
  final bool Function() _hasJournal;

  /// What the entry shows: off, or on with the last durable backup. Updated
  /// after every run and every change of the journey.
  final ValueNotifier<BackupSummary> summary = ValueNotifier(BackupSummary.off);

  @visibleForTesting
  BackupMetadataFeature.forTesting(
    this._locator,
    this._destinations,
    this.trigger,
    this._summary,
    this._run,
    this._repository,
    this._hashcover,
    this._confirmTimeout,
    this._hasJournal,
  );

  /// The entry's status line: off, or on with the last durable backup.
  String statusLabel(BuildContext context) => backupSummaryLabel(
    BackupMetadataLocalizations.of(context),
    summary.value,
    Localizations.localeOf(context).toString(),
  );

  /// Reads the journal only, never a storage, and only once it exists.
  Future<void> refreshSummary() async {
    final read = await _summary.execute();
    if (read case Ok(:final value)) summary.value = value;
  }

  /// Reads the default Bitcoin wallet's latest backup from the configured
  /// destination (never the local journal) and returns its SHRINCS state, or
  /// null if none.
  ///
  /// Pre-sign flow: reserve -> save -> [confirmHashcoverState] ->
  /// [readHashcoverState] -> sign statefully (or stateless on `Err`).
  Future<Result<BackupHashcoverState?, BackupMetadataFailure>>
  readHashcoverState(BitcoinNetwork network) => !_hasJournal()
      ? Future.value(const Err(BackupMetadataNotReadyFailure()))
      : _repository.readHashcoverState(network);

  /// Completes `Ok` after a confirmed destination backup carrying [state.key],
  /// [state.holder], and `next_counter >= state.nextCounter`.
  ///
  /// Pre-sign flow: reserve -> save -> [confirmHashcoverState] ->
  /// [readHashcoverState] -> sign statefully (or stateless on `Err`).
  Future<Result<void, BackupMetadataFailure>> confirmHashcoverState(
    BitcoinNetwork network,
    BackupHashcoverState state,
  ) async {
    final source = _hashcover;
    if (source == null || !_hasJournal()) {
      return const Err(BackupMetadataNotReadyFailure());
    }
    try {
      if (await source.current(network) != state) {
        return const Err(BackupMetadataIncompatibleFailure());
      }
    } on Exception {
      return const Err(BackupMetadataUnexpectedFailure());
    }
    final deadline = Stopwatch()..start();
    bool matches(BackupRunStatus s) =>
        switch (_run.confirmedHashcover(s, network)) {
          final c? =>
            c.key == state.key &&
                c.holder == state.holder &&
                c.nextCounter >= state.nextCounter,
          null => false,
        };
    const errT = Err<void, BackupMetadataFailure>(
      BackupMetadataUnexpectedFailure(),
    );
    try {
      if (_run.activeRun case final active?) {
        final rem = _confirmTimeout - deadline.elapsed;
        if (rem <= Duration.zero) return errT;
        final prior = await active.timeout(rem);
        if (prior case Ok(:final value) when matches(value)) {
          return const Ok(null);
        }
      }
      final rem = _confirmTimeout - deadline.elapsed;
      if (rem <= Duration.zero) return errT;
      trigger.cancelPendingDebounce();
      final outcome = await _run.execute(afterRun: refreshSummary).timeout(rem);
      if (outcome case Err(:final failure)) return Err(failure);
      final s = (outcome as Ok<BackupRunStatus, BackupMetadataFailure>).value;
      if (matches(s)) return const Ok(null);
      final g = s.groups
          .where((g) => g.group.network == network && g.group.isDefault)
          .firstOrNull;
      if (s.destination == null || g == null || !g.included) {
        return const Err(BackupMetadataNotReadyFailure());
      }
      return Err(g.failure ?? const BackupMetadataUnexpectedFailure());
    } on Object {
      return errT;
    }
  }

  /// Composes the member over its owners. Nothing is read, written or
  /// scheduled until the user turns the feature on.
  static BackupMetadataFeature open({
    required GetIt locator,
    required SecretsInventory inventory,
    required Secrets secrets,
    required Labels labels,
    required Stream<void> walletChanges,
    required Stream<void> bip85Changes,
    required Stream<void> silentChanges,
    required File journal,
    required BackupMetadataKey journalKey,
    List<BackupStorage>? storages,
    String? defaultBitcoinWalletLabel,
    String? unnamedWalletLabel,
    required SilentMetadata silent,
    required Future<bool> Function(Fingerprint, BitcoinNetwork) backupVerified,
    required BackupAlertLocale alertLocale,
    BackupHashcoverSource? hashcover,
    Duration confirmTimeout = const Duration(seconds: 60),
  }) {
    final store = BackupMetadataStore(path: journal.path, key: journalKey);
    // The folder is offered on Android only: iOS has not been qualified on a
    // device yet.
    final all =
        storages ??
        [
          GoogleDriveBackupStorage(),
          if (Platform.isAndroid)
            FolderBackupStorage(BackupFolderGrantStore(store)),
        ];
    final english = lookupBackupMetadataLocalizations(const Locale('en'));
    final secretsPort = MetadataBackupSecrets(
      inventory,
      secrets,
      silent: silent,
    );
    final inventoryPort = data.MetadataBackupInventory(
      wallets: () => inventory.metadataBackupWallets(secrets),
      store: store,
      secrets: secretsPort,
      // Group names are stored by the journal's owner, outside any widget
      // tree: until they carry a key instead of a string, the English catalog.
      defaultBitcoinWalletLabel:
          defaultBitcoinWalletLabel ?? english.defaultBitcoinWallet,
      unnamedWalletLabel: unnamedWalletLabel ?? english.unnamedWallet,
      backupVerified: backupVerified,
    );
    final labelsPort = MetadataBackupLabels(
      inventory: inventoryPort,
      backups: labels.backup,
    );
    BackupMetadataLocator.setup(
      locator: locator,
      store: store,
      inventory: inventoryPort,
      labels: labelsPort,
      secrets: secretsPort,
      codec: const SeedBackupMetadataCodec(),
      storages: all,
      attention: LocalBackupAttention(locale: alertLocale),
      hashcover: hashcover,
    );
    final summary = locator<GetBackupSummaryUsecase>();
    final run = locator<RunBackupUsecase>();
    late final BackupMetadataFeature feature;
    feature = BackupMetadataFeature.forTesting(
      locator,
      [for (final s in all) s.destination],
      BackupMetadataTrigger(
        run: run,
        changes: [
          labelsPort.changes,
          walletChanges,
          bip85Changes,
          silentChanges,
          if (hashcover != null) hashcover.changes,
        ],
        hasJournal: journal.existsSync,
        afterRun: () => feature.refreshSummary(),
      ),
      summary,
      run,
      locator<BackupMetadataRepository>(),
      hashcover,
      confirmTimeout,
      journal.existsSync,
    );
    if (journal.existsSync()) unawaited(feature.refreshSummary());
    return feature;
  }

  /// The page of the data backup journey, to mount in the host router.
  Widget page({required VoidCallback onClose}) => _BackupMetadataView(
    onChanged: refreshSummary,
    settings: () => _locator<BackupMetadataSettingsCubit>(),
    restore: () => _locator<BackupMetadataRestoreCubit>(),
    destinations: _destinations,
    onClose: onClose,
  );
}

class _BackupMetadataView extends StatefulWidget {
  final Future<void> Function() onChanged;
  final BackupMetadataSettingsCubit Function() settings;
  final BackupMetadataRestoreCubit Function() restore;
  final List<BackupDestination> destinations;
  final VoidCallback onClose;

  const _BackupMetadataView({
    required this.onChanged,
    required this.settings,
    required this.restore,
    required this.destinations,
    required this.onClose,
  });

  @override
  State<_BackupMetadataView> createState() => _BackupMetadataViewState();
}

class _BackupMetadataViewState extends State<_BackupMetadataView> {
  late final BackupMetadataSettingsCubit _settings = widget.settings();
  late final BackupMetadataRestoreCubit _restore = widget.restore();
  late final StreamSubscription<BackupMetadataSettingsState> _changes =
      _settings.stream.listen((_) => unawaited(widget.onChanged()));

  @override
  void initState() {
    super.initState();
    // Subscribe now: the summary follows every change of the journey.
    _changes;
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    unawaited(_settings.close());
    unawaited(_restore.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BackupMetadataFlow(
    settings: _settings,
    restore: _restore,
    destinations: widget.destinations,
    onClose: widget.onClose,
  );
}
