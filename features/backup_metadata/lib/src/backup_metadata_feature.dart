import 'dart:async';

import 'package:silent/metadata.dart';

import 'dart:io';

import 'package:backup_storage/backup_storage.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueListenable, defaultTargetPlatform, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:labels/labels.dart' show Labels;
import 'package:material_ui/material_ui.dart' show MaterialPageRoute;
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart'
    show BackupSession, MetadataBackupInventory;
import 'package:secrets/secrets.dart' show Secrets;
import 'package:secrets/storage.dart' show SecretsInventory;

import '../generated/l10n/backup_metadata_localizations.dart';
import 'backup_metadata_locator.dart';
import 'data/backup_folder_grant_store.dart';
import 'data/backup_metadata_store.dart';
import 'data/data_backup_availability.dart';
import 'data/data_backup_flag_repository.dart';
import 'domain/usecases/read_data_backup_flag_usecase.dart';
import 'domain/usecases/set_data_backup_flag_usecase.dart';
import 'views/data_backup_flag_row.dart';
import 'data/local_backup_attention.dart';
import 'data/seed_backup_metadata_codec.dart';
import 'data/metadata_backup_inventory.dart' as data;
import 'data/metadata_backup_labels.dart';
import 'data/metadata_backup_secrets.dart';
import 'domain/backup_metadata_failure.dart';
import 'domain/entities/backup_summary.dart';
import 'domain/entities/discovered_backup.dart';
import 'domain/entities/drive_backup_creation.dart';
import 'domain/entities/drive_backup_restore.dart';
import 'domain/repositories/drive_backup_repository.dart';
import 'domain/usecases/back_up_to_drive_usecase.dart';
import 'domain/usecases/back_up_to_folder_usecase.dart';
import 'domain/usecases/get_backup_summary_usecase.dart';
import 'domain/usecases/restore_from_drive_usecase.dart';
import 'domain/usecases/restore_from_folder_usecase.dart';
import 'domain/usecases/run_backup_usecase.dart';
import 'presentation/backup_metadata_restore_cubit.dart';
import 'presentation/backup_metadata_settings_cubit.dart';
import 'backup_metadata_flow.dart';
import 'backup_metadata_summary.dart';

part 'backup_metadata.dart';
part 'folder_restore_navigation.dart';

List<BackupStorage> defaultBackupStorages(FolderGrantStore folderGrants) => [
  GoogleDriveBackupStorage(),
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS))
    FolderBackupStorage(folderGrants),
];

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
  final BackupMetadata capability;
  final BackupMetadataEntrySummary _summary;
  final DataBackupAvailability _availability;

  /// Whether Data backup is offered in the app's screens. Only screens depend
  /// on it: a configured backup keeps running when it is false.
  ValueListenable<bool> get availability => _availability.listenable;

  /// The availability once the stored switch is read, or false after a short
  /// wait: a flow reads this when it opens, never the unloaded default.
  Future<bool> resolveAvailability() => _availability.resolve();

  /// Stores the Data backup switch, the one every consumer reads. False when
  /// it could not be written, the last confirmed value then standing.
  Future<bool> setDataBackupEnabled(bool enabled) async =>
      await _availability.setEnabled(enabled) is Ok;

  /// Releases the availability's subscription and notifier, and the trigger.
  Future<void> dispose() async {
    await trigger.dispose();
    await _availability.dispose();
    _summary.dispose();
  }

  /// The one switch that offers Data backup, for the developer settings.
  Widget developerSwitch(BuildContext context) =>
      DataBackupFlagRow(availability: _availability);

  /// What the entry shows: off, or on with the last durable backup. Updated
  /// after every run and every change of the journey.
  ValueListenable<BackupSummary?> get summary => _summary;

  BackupMetadataFeature._(
    this._locator,
    this._destinations,
    this.trigger,
    this.capability,
    this._summary,
    this._availability,
  );

  /// Localized state and destination details for the Backup settings row.
  ({String status, String? detail})? settingsSummary(BuildContext context) =>
      switch (_summary.value) {
        final value? => backupSummaryRow(
          BackupMetadataLocalizations.of(context),
          value,
          Localizations.localeOf(context).toString(),
        ),
        null => null,
      };

  /// Observes the local journal without opening a backup destination.
  Future<void> refreshSummary() => _summary.refresh();

  /// Composes the member over its owners. Observations do not create a
  /// journal or access a backup destination.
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
    required bool Function() developerOptions,
    required Stream<bool> developerOptionsChanges,
  }) {
    final store = BackupMetadataStore(path: journal.path, key: journalKey);
    final all =
        storages ?? defaultBackupStorages(BackupFolderGrantStore(store));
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
    );
    final summary = locator<GetBackupSummaryUsecase>();
    final flag = DataBackupFlagRepository(store);
    final availability = DataBackupAvailability(
      ReadDataBackupFlagUsecase(flag),
      SetDataBackupFlagUsecase(flag),
      developerOptions: developerOptions(),
      developerOptionsChanges: developerOptionsChanges,
    );
    late final BackupMetadataFeature feature;
    feature = BackupMetadataFeature._(
      locator,
      [for (final storage in all) storage.destination],
      BackupMetadataTrigger(
        run: locator<RunBackupUsecase>(),
        changes: [
          labelsPort.changes,
          walletChanges,
          bip85Changes,
          silentChanges,
        ],
        hasJournal: journal.existsSync,
        afterRun: () => feature.refreshSummary(),
      ),
      BackupMetadata._(
        locator(),
        locator(),
        locator(),
        locator(),
        all.whereType<FolderBackupStorage>().firstOrNull,
        (copies, onClose, onApplied) => _BackupMetadataView(
          onChanged: () async {},
          settings: () => locator<BackupMetadataSettingsCubit>(),
          restore: () => locator<BackupMetadataRestoreCubit>(),
          destinations: const [BackupDestination.folder],
          onClose: onClose,
          startInRestore: true,
          folderCopies: copies,
          onFolderRestoreCompleted: onApplied,
        ),
        summary,
        () => feature.refreshSummary(),
      ),
      BackupMetadataEntrySummary(summary.execute),
      availability,
    );
    unawaited(availability.load());
    unawaited(feature.refreshSummary());
    return feature;
  }

  /// The page of the data backup journey, to mount in the host router.
  Widget page({
    required VoidCallback onClose,
    bool startInRestore = false,
    VoidCallback? onRestoreCompleted,
  }) => _BackupMetadataView(
    onChanged: refreshSummary,
    settings: () => _locator<BackupMetadataSettingsCubit>(),
    restore: () => _locator<BackupMetadataRestoreCubit>(),
    destinations: _destinations,
    onClose: onClose,
    startInRestore: startInRestore,
    onRestoreCompleted: onRestoreCompleted,
  );
}

class _BackupMetadataView extends StatefulWidget {
  final Future<void> Function() onChanged;
  final BackupMetadataSettingsCubit Function() settings;
  final BackupMetadataRestoreCubit Function() restore;
  final List<BackupDestination> destinations;
  final VoidCallback onClose;
  final bool startInRestore;
  final VoidCallback? onRestoreCompleted;
  final List<DiscoveredBackup>? folderCopies;
  final ValueChanged<bool>? onFolderRestoreCompleted;

  const _BackupMetadataView({
    required this.onChanged,
    required this.settings,
    required this.restore,
    required this.destinations,
    required this.onClose,
    required this.startInRestore,
    this.onRestoreCompleted,
    this.folderCopies,
    this.onFolderRestoreCompleted,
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
    startInRestore: widget.startInRestore,
    onRestoreCompleted: widget.onRestoreCompleted,
    folderCopies: widget.folderCopies,
    onFolderRestoreCompleted: widget.onFolderRestoreCompleted,
  );
}
