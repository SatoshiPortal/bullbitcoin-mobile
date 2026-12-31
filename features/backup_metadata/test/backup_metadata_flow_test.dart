import 'dart:async';
import 'dart:io';
import 'dart:ui' show Tristate;
import 'dart:typed_data';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/backup_metadata_ui.dart';
import 'package:backup_metadata/setup.dart'
    show BackupLabelsPort, BackupSessionRef, SecretsRestoreReport;
import 'package:backup_metadata/src/domain/content_sanitizer.dart';
import 'package:backup_metadata/src/domain/repositories/backup_metadata_repository.dart';
import 'package:backup_metadata/src/domain/usecases/apply_restore_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/configure_backup_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/discover_backups_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/get_backup_status_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/preview_restore_usecase.dart';
import 'package:backup_metadata/src/domain/usecases/run_backup_usecase.dart';
import 'package:backup_metadata/src/presentation/backup_metadata_restore_cubit.dart';
import 'package:backup_metadata/src/presentation/backup_metadata_settings_cubit.dart';
import 'package:backup_metadata/src/backup_metadata_flow.dart';
import 'package:backup_metadata/src/backup_metadata_format.dart';
import 'package:backup_storage/backup_storage.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/backup.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, MaterialApp, Size, ThemeData;
import 'package:primitives/primitives.dart';

import 'support/fake_backup_secrets.dart';

final class _Repository implements BackupMetadataRepository {
  BackupDestination? destination;
  String? account = 'user@example.test';
  Set<String> included = {};
  final List<String> calls = [];
  final List<bool> reselects = [];
  ({BackupDestination? destination, Set<String> groups, bool delete})?
  configured;
  BackupDestination? staged;
  bool failRun = false;
  bool failDiscover = false;
  int excluded = 0;
  bool failConfigure = false;
  bool cancelStage = false;
  bool accessLostOnReuse = false;

  /// Holds the matching call until the test completes it.
  Completer<void>? stageGate;
  Completer<void>? stageGroupsGate;
  Completer<void>? discardGate;
  bool accountChanged = false;
  String? accountName;
  BackupActionReason? actionReason;
  List<DiscoveredBackup> found = const [];

  final group = BackupGroup(
    id: 'g',
    displayName: 'Savings',
    network: BitcoinNetwork.regtest,
    bitcoinWalletIds: ['w'],
    liquidWalletIds: [],
    bitcoinPublicDescriptors: ['d'],
    seedBackupVerified: true,
    secretReference: 'secret',
  );

  /// Groups beyond [group], such as a watch-only wallet or ambiguous descriptors.
  final List<BackupGroup> others = [];
  bool pending = false;
  List<UnsupportedWallet> unsupported = const [];
  String? savedName;

  List<BackupGroup> get allGroups => [group, ...others];

  BackupRunStatus get _status => BackupRunStatus(
    destination: destination,
    account: account,
    accountName: destination == null ? null : savedName,
    groups: [
      for (final g in allGroups)
        BackupGroupStatus(
          group: g,
          included: included.contains(g.id),
          excluded: included.contains(g.id) && g == group ? excluded : 0,
          pendingChanges: included.contains(g.id) && (pending || g.ambiguous),
          lastDurableBackup: included.contains(g.id)
              ? DateTime.utc(2026, 11, 1)
              : null,
          failure: !included.contains(g.id)
              ? null
              : g.ambiguous
              ? const BackupMetadataIncompatibleFailure()
              : actionReason != null
              ? const BackupMetadataUnexpectedFailure()
              : accountChanged
              ? const BackupMetadataAccountChangedFailure()
              : failRun
              ? const BackupMetadataUnexpectedFailure()
              : null,
          actionNeeded: !included.contains(g.id)
              ? null
              : g.ambiguous
              ? BackupActionReason.ambiguous
              : actionReason ??
                    (accountChanged ? BackupActionReason.accountChanged : null),
        ),
    ],
    unsupported: unsupported,
    unattributedCount: 0,
  );

  @override
  Future<Result<BackupRunStatus, BackupMetadataFailure>> run({
    BackupSessionRef? session,
    bool automatic = false,
    bool verifyRemote = false,
  }) async {
    calls.add('run');
    return Ok(_status);
  }

  @override
  Future<Result<BackupRunStatus, BackupMetadataFailure>> status() async {
    calls.add('status');
    return Ok(_status);
  }

  @override
  Future<Result<BackupSummary, BackupMetadataFailure>> summary() async => Ok(
    BackupSummary(
      enabled: destination != null && included.isNotEmpty,
      destination: destination,
    ),
  );

  @override
  Future<Result<BackupConfirmation, BackupMetadataFailure>> stage(
    BackupDestination destination,
    Set<String> groups, {
    required bool reselect,
  }) async {
    calls.add('stage');
    reselects.add(reselect);
    await stageGate?.future;
    if (!reselect && accessLostOnReuse) {
      return const Err(BackupMetadataAccessLostFailure());
    }
    if (cancelStage) return const Err(BackupMetadataCancelledFailure());
    if (failConfigure) return const Err(BackupMetadataUnexpectedFailure());
    staged = destination;
    return Ok(
      BackupConfirmation(
        destination: destination,
        account: account ?? 'unknown',
        accountName: accountName,
        generation: 0,
        session: FakeSession('scope'),
        token: 'token',
        groups: groups,
      ),
    );
  }

  Set<String>? stagedGroups;
  bool failStageGroups = false;
  BackupMetadataFailure? stageGroupsFailure;

  /// A discard that fails, as with a keystore that is still locked.
  BackupMetadataFailure? discardFailure;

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
    stagedGroups = groups;
    return Ok(
      BackupConfirmation(
        destination: authorized.destination,
        account: authorized.account,
        accountName: authorized.accountName,
        pick: authorized.pick,
        generation: authorized.generation,
        session: authorized.session,
        token: authorized.token,
        groups: groups,
      ),
    );
  }

  @override
  Future<Result<void, BackupMetadataFailure>> discardStaged(
    BackupConfirmation confirmation,
  ) async {
    calls.add('discard');
    await discardGate?.future;
    final failure = discardFailure;
    if (failure != null) return Err(failure);
    staged = null;
    return const Ok(null);
  }

  @override
  Future<Result<void, BackupMetadataFailure>> include(
    Set<String> groups,
    BackupConfirmation confirmation,
  ) async {
    calls.add('include');
    included = groups;
    destination = confirmation.destination;
    accountChanged = false;
    return const Ok(null);
  }

  @override
  Future<Result<List<DiscoveredBackup>, BackupMetadataFailure>> discover(
    BackupDestination destination,
  ) async {
    calls.add('discover:${destination.name}');
    if (failDiscover) return const Err(BackupMetadataUnexpectedFailure());
    return Ok(found);
  }

  @override
  Future<Result<void, BackupMetadataFailure>> configure({
    required BackupDestination? destination,
    required Set<String> groups,
    required bool deleteOwnedFiles,
  }) async {
    calls.add('configure');
    if (failConfigure && destination != null) {
      return const Err(BackupMetadataUnexpectedFailure());
    }
    configured = (
      destination: destination,
      groups: groups,
      delete: deleteOwnedFiles,
    );
    this.destination = destination;
    included = groups;
    if (destination != null) accountChanged = false;
    return const Ok(null);
  }
}

/// Labels that preview a plan and apply when allowed, counting each effect.
final class _Labels implements BackupLabelsPort {
  bool failApply = false;
  List<LabelConflict> conflicts = const [];
  int unchanged = 0;
  MergeChoices? applied;
  void Function()? onApply;
  int previews = 0;
  int applies = 0;

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  Future<Result<LabelsSnapshot, BackupMetadataFailure>> capture(
    BackupSessionRef session,
    BackupGroup group,
  ) async => Ok(
    LabelsSnapshot(records: const [], unattributedCount: 0, skippedCount: 0),
  );

  @override
  Future<Result<MergePlan, BackupMetadataFailure>> preview(
    BackupSessionRef session,
    BackupGroup group,
    LabelsSnapshot incoming,
  ) async {
    previews++;
    return Ok(
      MergePlan(
        groupId: group.id,
        baseDigest: 'base',
        additions: const [],
        unchanged: unchanged,
        conflicts: conflicts,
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
    applies++;
    applied = choices;
    onApply?.call();
    if (failApply) return const Err(BackupMetadataUnexpectedFailure());
    return Ok(
      ApplyReport(
        labelsApplied: 3,
        labelsUnchanged: 0,
        labelsRejected: const {},
        freezes: const {},
      ),
    );
  }
}

SecretsRestoreReport _secretsReport({
  int added = 0,
  bool refused = false,
  int labels = 0,
}) => SecretsRestoreReport(
  walletsMatched: 1,
  walletsUnmatched: 0,
  walletLabelsApplied: labels,
  walletBirthdaysApplied: 0,
  derivationsAdded: added,
  derivationsUpdated: 0,
  derivationsRefused: refused,
);

BackupGroup _group(
  String id,
  String name, {
  bool watchOnly = false,
  bool ambiguous = false,
  bool verified = true,
}) => BackupGroup(
  id: id,
  displayName: name,
  network: BitcoinNetwork.regtest,
  bitcoinWalletIds: ['w$id'],
  liquidWalletIds: const [],
  bitcoinPublicDescriptors: ['d$id'],
  seedBackupVerified: verified,
  secretReference: watchOnly ? null : 'secret$id',
  ambiguous: ambiguous,
);

// BullTopBar renders its title in uppercase, independently of the semantics label.
Finder barTitle(String text) => find.text(text.toUpperCase());

void main() {
  late _Repository repository;
  late _Labels labels;
  late FakeBackupSecrets secrets;
  var excludedInFile = 0;
  late BackupMetadataSettingsCubit settings;
  late BackupMetadataRestoreCubit restore;
  final l10n = lookupBackupMetadataLocalizations(const Locale('en'));
  final french = lookupBackupMetadataLocalizations(const Locale('fr'));
  var closed = 0;

  setUpAll(() async {
    await initializeDateFormatting();
    final font = [
      File('assets/fonts/GolosText.ttf'),
      File('../../assets/fonts/GolosText.ttf'),
    ].firstWhere((file) => file.existsSync());
    await (FontLoader(
      BullTypography.fontFamily,
    )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  DiscoveredBackup backup({
    BackupContent? content,
    BackupGroup? group,
    String? locationName,
    int unmatchedAccounts = 0,
  }) => DiscoveredBackup(
    group: group ?? repository.group,
    unmatchedAccounts: unmatchedAccounts,
    destination: BackupDestination.googleDrive,
    locationName: locationName,
    storedAt: DateTime.utc(2026, 11, 1),
    content:
        content ??
        BackupContent(
          excluded: excludedInFile,
          labels: LabelsSnapshot(
            records: const [],
            unattributedCount: 0,
            skippedCount: 0,
          ),
          wallets: const [],
          derivations: const [],
        ),
    scope: secrets.live,
  );

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    bool startInRestore = false,
    VoidCallback? onRestoreCompleted,
    List<BackupDestination> destinations = const [
      BackupDestination.googleDrive,
    ],
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final type = BullTypography.standard.resolved(testBullTheme.text);
    settings = BackupMetadataSettingsCubit(
      GetBackupStatusUsecase(repository),
      ConfigureBackupUsecase(repository),
      RunBackupUsecase(repository, secrets),
    );
    restore = BackupMetadataRestoreCubit(
      DiscoverBackupsUsecase(repository),
      PreviewRestoreUsecase(labels),
      ApplyRestoreUsecase(labels, secrets),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('fr')],
        localizationsDelegates: const [
          backupMetadataLocalizationsDelegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: ThemeData(
          fontFamily: BullTypography.fontFamily,
          textTheme: type.toTextTheme(),
          extensions: bullUiExtensions(
            colors: testBullTheme,
            brightness: Brightness.light,
            typography: type,
          ),
        ),
        home: BackupMetadataFlow(
          settings: settings,
          restore: restore,
          destinations: destinations,
          onClose: () => closed++,
          startInRestore: startInRestore,
          onRestoreCompleted: onRestoreCompleted,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    repository = _Repository();
    labels = _Labels();
    secrets = FakeBackupSecrets();
    closed = 0;
    excludedInFile = 0;
  });

  Finder findHeader(String title) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.header == true &&
        widget.properties.label == title,
    description: 'top bar header $title',
  );

  testWidgets('restore entry opens the location step without authorizing', (
    tester,
  ) async {
    await pump(tester, startInRestore: true);
    expect(findHeader(l10n.restoreFromTitle), findsOneWidget);
    expect(find.text(l10n.googleDrive), findsOneWidget);
    expect(repository.calls, isNot(contains('discover')));
    expect(repository.calls, isNot(contains('stage')));
  });

  /// The page titles and the main buttons are drawn in capitals.
  Finder label(String text) => find.text(text).evaluate().isEmpty
      ? find.text(text.toUpperCase())
      : find.text(text);

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(label(text));
    await tester.pumpAndSettle();
  }

  /// Continue on the location page; a Google account is then confirmed.
  Future<void> continueLocation(WidgetTester tester) async {
    await tapText(tester, l10n.continueAction);
    if (find.text(l10n.accountUse.toUpperCase()).evaluate().isNotEmpty) {
      await tapText(tester, l10n.accountUse);
    }
  }

  Future<void> tapBack(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
  }

  void on() => repository
    ..destination = BackupDestination.googleDrive
    ..included = {'g'};

  /// Intro to the confirmation with Drive chosen and the default wallets.
  Future<void> createToConfirm(WidgetTester tester) async {
    await tapText(tester, l10n.createBackup);
    await tapText(tester, l10n.googleDrive);
    await continueLocation(tester);
    await tapText(tester, l10n.continueAction);
  }

  Future<void> accessible(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  }

  group('turning on', () {
    testWidgets('nothing is preselected and nothing is read or sent', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      expect(repository.calls, ['status'], reason: 'reading the status only');
      expect(label(l10n.createBackup), findsOneWidget);
      await accessible(tester);

      await tapText(tester, l10n.createBackup);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
      expect(find.text(l10n.googleDrive), findsOneWidget);
      expect(
        find.text('Saved in your Google account. Keeps the 3 latest copies.'),
        findsOneWidget,
      );
      expect(find.text(l10n.iCloud), findsNothing);
      expect(find.text(l10n.customLocation), findsNothing);
      Tristate drive() => tester
          .getSemantics(find.bySemanticsLabel(RegExp(l10n.driveDescription)))
          .getSemanticsData()
          .flagsCollection
          .isSelected;
      expect(drive(), Tristate.isFalse);
      // Continue stays disabled until a location is picked.
      await tester.tap(
        find.text(l10n.continueAction.toUpperCase()),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.chooseWhatToBackUp), findsNothing);
      await accessible(tester);

      await tapText(tester, l10n.googleDrive);
      expect(drive(), Tristate.isTrue);
      expect(repository.calls, ['status']);
      await accessible(tester);
      handle.dispose();
    });

    testWidgets('the location, the account and the wallets are confirmed', (
      tester,
    ) async {
      await pump(tester);
      await createToConfirm(tester);

      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);
      expect(find.text('user@example.test'), findsOneWidget);
      expect(find.text('Savings'), findsOneWidget);
      expect(find.text(l10n.savesWhileOpen), findsOneWidget);
      await accessible(tester);
      // The destination is stored with no wallet: nothing can be sent yet.
      expect(repository.staged, BackupDestination.googleDrive);
      expect(repository.destination, isNull);
      expect(repository.calls, isNot(contains('run')));
      expect(repository.calls, isNot(contains('include')));

      await tapText(tester, l10n.turnOn);
      expect(repository.calls, containsAllInOrder(['stage', 'include', 'run']));
      expect(repository.included, {'g'});
      // Success appears once the copy is verified.
      expect(find.text(l10n.successTitle), findsOneWidget);
      await accessible(tester);
      await tapText(tester, l10n.done);
      expect(label(l10n.statusUpToDate), findsOneWidget);
    });

    testWidgets('Back on the confirmation sends nothing and keeps it off', (
      tester,
    ) async {
      await pump(tester);
      await createToConfirm(tester);
      await tapBack(tester);
      // The authorization stays for the wallets to bind again.
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      expect(repository.calls, isNot(contains('discard')));
      await tapBack(tester);

      expect(repository.calls, isNot(contains('run')));
      expect(repository.calls, isNot(contains('include')));
      expect(repository.calls, contains('discard'));
      expect(repository.destination, isNull);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
    });

    testWidgets('an interrupted turn-on starts again from the intro', (
      tester,
    ) async {
      // A destination was granted, but never confirmed.
      repository.staged = BackupDestination.googleDrive;
      await pump(tester);
      expect(label(l10n.createBackup), findsOneWidget);
      expect(label(l10n.backUpNow), findsNothing);
      expect(repository.calls, isNot(contains('run')));
    });

    testWidgets('a cancelled or failed choice changes nothing', (tester) async {
      repository.failConfigure = true;
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);

      expect(repository.calls, isNot(contains('run')));
      expect(repository.calls, isNot(contains('include')));
      expect(barTitle(l10n.confirmTitle), findsNothing);
      expect(findHeader(l10n.confirmTitle), findsNothing);
      expect(
        find.text('${l10n.authFailed(l10n.googleDrive)} ${l10n.noLocationYet}'),
        findsOneWidget,
      );
      expect(repository.included, isEmpty);
      await accessible(tester);

      repository.failConfigure = false;
      await tapText(tester, l10n.tryAgain);
      await tapText(tester, l10n.accountUse);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      await tapBack(tester);
    });

    testWidgets('the first backup fails: retry or change the location', (
      tester,
    ) async {
      repository.failRun = true;
      await pump(tester);
      await createToConfirm(tester);
      await tapText(tester, l10n.turnOn);

      expect(find.text(l10n.successTitle), findsNothing);
      expect(
        find.text(l10n.firstBackupFailed(l10n.googleDrive)),
        findsOneWidget,
      );
      await accessible(tester);
      await tapText(tester, l10n.retry);
      expect(repository.calls.where((call) => call == 'run'), hasLength(2));
      expect(find.text(l10n.successTitle), findsNothing);

      await tapText(tester, l10n.changeLocation);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
    });

    testWidgets('Back from the wallets discards the unconfirmed edits', (
      tester,
    ) async {
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      BullSwitch walletSwitch() =>
          tester.widget<BullSwitch>(find.byType(BullSwitch).first);
      expect(walletSwitch().value, isTrue);

      await tester.tap(find.byType(BullSwitch).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(walletSwitch().value, isFalse);
      // With no wallet selected there is nothing to confirm.
      await tester.tap(
        find.text(l10n.continueAction.toUpperCase()),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(repository.calls, isNot(contains('stageGroups')));

      await tapBack(tester);
      expect(repository.calls, contains('discard'));
      await continueLocation(tester);
      expect(walletSwitch().value, isTrue);
    });

    testWidgets('watch-only and descriptor-ambiguous wallets are told apart', (
      tester,
    ) async {
      repository.others.addAll([
        _group('c', 'Cold storage', watchOnly: true),
        _group('s', 'Joint account', ambiguous: true),
        _group('u', 'Spare', verified: false),
      ]);
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);

      expect(
        find.text('${l10n.watchOnlyKind} · ${l10n.networkBitcoinRegtest}'),
        findsOneWidget,
      );
      expect(find.text(l10n.sharedKeyReason), findsOneWidget);
      final switches = tester
          .widgetList<BullSwitch>(find.byType(BullSwitch))
          .map((widget) => widget.value)
          .toList();
      // Savings and Spare on; Cold storage off; Joint account unavailable.
      expect(switches, [true, false, false, true]);
      expect(
        tester.widget<BullSwitch>(find.byType(BullSwitch).at(2)).onChanged,
        isNull,
      );
      expect(find.text(l10n.unverifiedWallet('Spare')), findsOneWidget);
      await accessible(tester);

      await tester.tap(find.byType(BullSwitch).at(1), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tapText(tester, l10n.continueAction);
      await tapText(tester, l10n.turnOn);
      expect(repository.included, {'g', 'c', 'u'});
    });
  });

  group('authorizing before choosing the wallets', () {
    testWidgets(
      'the location is authorized first, then wallets, then confirm',
      (tester) async {
        await pump(tester);
        await tapText(tester, l10n.createBackup);
        await tapText(tester, l10n.googleDrive);
        await continueLocation(tester);

        // The picker or sign-in came before any wallet choice.
        expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
        expect(repository.calls, ['status', 'stage', 'status']);
        expect(repository.reselects, [true]);
        expect(repository.included, isEmpty);

        await tapText(tester, l10n.continueAction);
        // The wallets are bound to the same authorization: no second stage.
        expect(repository.calls, ['status', 'stage', 'status', 'stageGroups']);
        expect(repository.stagedGroups, {'g'});
        expect(barTitle(l10n.confirmTitle), findsOneWidget);
        expect(findHeader(l10n.confirmTitle), findsOneWidget);
        expect(repository.included, isEmpty);

        await tapText(tester, l10n.turnOn);
        expect(repository.calls.where((call) => call == 'stage'), hasLength(1));
        expect(repository.included, {'g'});
      },
    );

    testWidgets('going back to the wallets binds them again, without a pick', (
      tester,
    ) async {
      await pump(tester);
      await createToConfirm(tester);
      await tapBack(tester);
      await tester.tap(find.byType(BullSwitch).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BullSwitch).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tapText(tester, l10n.continueAction);

      expect(repository.calls.where((call) => call == 'stage'), hasLength(1));
      expect(
        repository.calls.where((call) => call == 'stageGroups'),
        hasLength(2),
      );
      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);
    });

    testWidgets('a wallet-only edit stays non-interactive', (tester) async {
      on();
      await pump(tester);
      await tapText(tester, l10n.changeWallets);
      await tapText(tester, l10n.continueAction);
      expect(repository.calls, isNot(contains('stageGroups')));
      expect(repository.reselects, [false]);
      await tapBack(tester);
    });

    testWidgets('a dismissed picker is a cancellation, not a failure', (
      tester,
    ) async {
      repository.cancelStage = true;
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);

      expect(
        find.text('${l10n.cancelledNothing} ${l10n.noLocationYet}'),
        findsOneWidget,
      );
      expect(find.textContaining('could not be set up'), findsNothing);
      await accessible(tester);

      repository.cancelStage = false;
      await tapText(tester, l10n.tryAgain);
      await tapText(tester, l10n.accountUse);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
    });

    testWidgets('a cancelled change keeps saying where backups still go', (
      tester,
    ) async {
      on();
      repository.cancelStage = true;
      await pump(tester);
      await tapText(tester, l10n.changeLocation);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      expect(
        find.text(
          '${l10n.cancelledNothing} '
          '${l10n.backupsStillGoTo(l10n.googleDrive)}',
        ),
        findsOneWidget,
      );
      await tapText(tester, l10n.back);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
    });

    testWidgets('a stale binding is reported and nothing is confirmed', (
      tester,
    ) async {
      repository.failStageGroups = true;
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      await tapText(tester, l10n.continueAction);
      expect(barTitle(l10n.confirmTitle), findsNothing);
      expect(findHeader(l10n.confirmTitle), findsNothing);
      expect(find.text(l10n.failureScopeChanged), findsOneWidget);
      expect(repository.included, isEmpty);
      await tester.pump(const Duration(seconds: 4));
    });
  });

  group('the folder or account name', () {
    testWidgets('management shows the folder by name and the provider row', (
      tester,
    ) async {
      repository
        ..destination = BackupDestination.folder
        ..included = {'g'}
        ..savedName = 'Documents';
      await pump(
        tester,
        destinations: const [
          BackupDestination.googleDrive,
          BackupDestination.folder,
        ],
      );
      expect(find.text('Documents'), findsOneWidget);
      expect(find.text(l10n.customLocation), findsNothing);
    });

    testWidgets('an older journal without a name falls back to the provider', (
      tester,
    ) async {
      repository
        ..destination = BackupDestination.folder
        ..included = {'g'};
      await pump(
        tester,
        destinations: const [
          BackupDestination.googleDrive,
          BackupDestination.folder,
        ],
      );
      expect(find.text(l10n.customLocation), findsOneWidget);
    });

    testWidgets('management shows the Drive account next to the location', (
      tester,
    ) async {
      on();
      repository.savedName = 'you@example.com';
      await pump(tester);
      expect(find.text(l10n.googleDrive), findsOneWidget);
      expect(find.text('you@example.com'), findsOneWidget);
    });
  });

  group('a step that is still pending', () {
    Future<void> toWallets(WidgetTester tester) async {
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
    }

    testWidgets('Back waits for the discard, then Continue is not stuck', (
      tester,
    ) async {
      await pump(tester);
      await toWallets(tester);
      final gate = repository.discardGate = Completer<void>();

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      // The discard is pending: the page stays and takes no other action.
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      expect(barTitle(l10n.whereToSave), findsNothing);
      expect(findHeader(l10n.whereToSave), findsNothing);
      await tester.tap(find.byTooltip('Back'), warnIfMissed: false);
      await tester.tap(
        find.text(l10n.continueAction.toUpperCase()),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(repository.calls.where((call) => call == 'discard'), hasLength(1));
      expect(repository.calls.where((call) => call == 'stage'), hasLength(1));

      gate.complete();
      await tester.pumpAndSettle();
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);

      // Continue now authorizes again instead of hanging on a busy cubit.
      repository.discardGate = null;
      await continueLocation(tester);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      expect(repository.calls.where((call) => call == 'stage'), hasLength(2));
    });

    testWidgets('Continue during an authorization cannot start another', (
      tester,
    ) async {
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      final gate = repository.stageGate = Completer<void>();

      await tester.tap(find.text(l10n.continueAction.toUpperCase()));
      await tester.pump();
      // The system screen is open: the page cannot be dismissed or repeated.
      expect(find.text(l10n.explorerOpenText), findsNothing);
      expect(find.text(l10n.driveSigningHeading), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);
      expect(repository.calls.where((call) => call == 'stage'), hasLength(1));

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10n.accountTitle), findsOneWidget);
    });

    testWidgets(
      'Back while the wallets are being bound waits, then cleans up',
      (tester) async {
        await pump(tester);
        await toWallets(tester);
        final gate = repository.stageGroupsGate = Completer<void>();

        await tester.tap(find.text(l10n.continueAction.toUpperCase()));
        await tester.pump();
        await tester.tap(find.byTooltip('Back'), warnIfMissed: false);
        await tester.pump();
        // Back is ignored while the binding is pending: the page does not pop
        // away from a staged choice.
        expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
        expect(repository.calls, isNot(contains('discard')));

        gate.complete();
        await tester.pumpAndSettle();
        expect(barTitle(l10n.confirmTitle), findsOneWidget);
        expect(findHeader(l10n.confirmTitle), findsOneWidget);
        await tapBack(tester);
        await tapBack(tester);
        expect(repository.calls, contains('discard'));
        expect(repository.staged, isNull, reason: 'nothing stays staged');
        expect(barTitle(l10n.whereToSave), findsOneWidget);
        expect(findHeader(l10n.whereToSave), findsOneWidget);
      },
    );

    testWidgets('Back from a wallet-only confirmation waits for the discard', (
      tester,
    ) async {
      on();
      await pump(tester);
      await tapText(tester, l10n.changeWallets);
      await tapText(tester, l10n.continueAction);
      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);
      final gate = repository.discardGate = Completer<void>();

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);
      await tester.tap(find.byTooltip('Back'), warnIfMissed: false);
      await tester.pump();
      expect(repository.calls.where((call) => call == 'discard'), hasLength(1));

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      repository.discardGate = null;
      await tapText(tester, l10n.continueAction);
      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);
    });
  });

  group('the Google account step', () {
    Future<void> toAccount(WidgetTester tester) async {
      repository.accountName = 'you@example.com';
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await tapText(tester, l10n.continueAction);
    }

    testWidgets('shows the account after sign-in and before the wallets', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await toAccount(tester);

      expect(find.text(l10n.accountTitle), findsOneWidget);
      expect(find.text('you@example.com'), findsOneWidget);
      expect(find.text(l10n.chooseWhatToBackUp), findsNothing);
      // Staged but not confirmed: nothing is on.
      expect(repository.included, isEmpty);
      expect(repository.destination, isNull);
      expect(
        tester
            .getSemantics(find.text(l10n.accountTitle))
            .getSemanticsData()
            .flagsCollection
            .isHeader,
        isTrue,
      );
      await accessible(tester);

      await tapText(tester, l10n.accountUse);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      await tapText(tester, l10n.continueAction);
      expect(find.text('you@example.com'), findsWidgets);
      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);
      handle.dispose();
    });

    testWidgets('another account waits for the discard, then signs in again', (
      tester,
    ) async {
      await toAccount(tester);
      final gate = repository.discardGate = Completer<void>();

      await tester.tap(find.text(l10n.accountUseAnother.toUpperCase()));
      await tester.pump();
      expect(find.text(l10n.accountTitle), findsOneWidget);
      expect(repository.calls.where((c) => c == 'stage'), hasLength(1));

      gate.complete();
      repository.discardGate = null;
      await tester.pumpAndSettle();
      expect(
        repository.calls,
        containsAllInOrder(['stage', 'discard', 'stage']),
      );
      expect(find.text(l10n.accountTitle), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);
    });

    testWidgets('Back drops the authorization and returns to the location', (
      tester,
    ) async {
      await toAccount(tester);
      await tapBack(tester);
      expect(repository.calls, contains('discard'));
      expect(repository.staged, isNull);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
    });

    testWidgets('a folder has no account step', (tester) async {
      await pump(tester, destinations: const [BackupDestination.folder]);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.customLocation);
      await tapText(tester, l10n.continueAction);
      expect(find.text(l10n.accountTitle), findsNothing);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
    });
  });

  group('unsupported wallets', () {
    Future<void> toWallets(WidgetTester tester) async {
      repository.unsupported = const [
        UnsupportedWallet(
          walletId: 'silent-payments',
          reason: UnsupportedReason.silentPayments,
        ),
        UnsupportedWallet(
          walletId: '3f9c-raw-identifier',
          reason: UnsupportedReason.other,
        ),
      ];
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
    }

    testWidgets('each says why once, under a readable name', (tester) async {
      final handle = tester.ensureSemantics();
      await toWallets(tester);

      expect(find.text(l10n.silentPaymentsWallet), findsOneWidget);
      expect(find.text(l10n.unsupportedWallet), findsOneWidget);
      expect(find.text('silent-payments'), findsNothing);
      expect(find.textContaining('raw-identifier'), findsNothing);
      // The reason appears once per wallet, not as a subtitle and a warning.
      expect(find.text(l10n.unsupported), findsNWidgets(2));
      final label = tester
          .getSemantics(
            find.bySemanticsLabel(RegExp(l10n.silentPaymentsWallet)),
          )
          .label;
      expect(
        RegExp(RegExp.escape(l10n.unsupported)).allMatches(label),
        hasLength(1),
      );
      await accessible(tester);
      handle.dispose();
    });

    testWidgets('their switches are off and cannot be turned on', (
      tester,
    ) async {
      await toWallets(tester);
      final switches = tester
          .widgetList<BullSwitch>(find.byType(BullSwitch))
          .toList();
      // Savings is on; the two unsupported wallets are off and inert.
      expect(switches.map((s) => s.value), [true, false, false]);
      expect(switches[1].onChanged, isNull);
      expect(switches[2].onChanged, isNull);
    });

    testWidgets('they are never part of the confirmed wallets', (tester) async {
      await toWallets(tester);
      await tapText(tester, l10n.continueAction);
      await tapText(tester, l10n.turnOn);
      expect(repository.included, {'g'});
    });
  });

  group('the approved copy', () {
    const both = [BackupDestination.googleDrive, BackupDestination.folder];

    Future<void> toFolderConfirm(WidgetTester tester) async {
      repository
        ..account = 'f3a1c0de'
        ..accountName = 'Documents';
      await pump(tester, destinations: both);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.customLocation);
      await tapText(tester, l10n.continueAction);
      await tapText(tester, l10n.continueAction);
    }

    testWidgets('the folder note says Continue opens the explorer now', (
      tester,
    ) async {
      await pump(tester, destinations: both);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.customLocation);
      expect(find.text(l10n.folderExplorerNow), findsOneWidget);
    });

    testWidgets('the confirmation names the folder, not its identifier', (
      tester,
    ) async {
      await toFolderConfirm(tester);
      expect(
        find.text(l10n.confirmHeadline('Savings', 'Documents')),
        findsOneWidget,
      );
      expect(find.text('Documents'), findsOneWidget, reason: 'Location row');
      expect(find.text(l10n.customLocation), findsNothing);
      expect(find.textContaining('f3a1c0de'), findsNothing);
      await accessible(tester);
    });

    testWidgets('the confirmation shows the Drive account beside Drive', (
      tester,
    ) async {
      repository.accountName = 'you@example.com';
      await pump(tester);
      await createToConfirm(tester);
      expect(
        find.text(l10n.confirmHeadline('Savings', l10n.googleDrive)),
        findsOneWidget,
      );
      expect(find.text(l10n.googleDrive), findsOneWidget);
      expect(find.text('you@example.com'), findsOneWidget);
    });

    testWidgets('wallet rows name the network after the kind', (tester) async {
      repository.others.add(_group('c', 'Cold storage', watchOnly: true));
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      expect(
        find.text('${l10n.recoveryPhraseKind} · ${l10n.networkBitcoinRegtest}'),
        findsOneWidget,
      );
      expect(
        find.text('${l10n.watchOnlyKind} · ${l10n.networkBitcoinRegtest}'),
        findsOneWidget,
      );
      expect(l10n.networkBitcoin, 'Bitcoin');
    });
  });

  group('Back with a staged choice that cannot be discarded', () {
    Future<void> toWallets(WidgetTester tester) async {
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
    }

    testWidgets('the wallets page stays until the keystore unlocks', (
      tester,
    ) async {
      await toWallets(tester);
      repository.discardFailure = const BackupMetadataNotReadyFailure();

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump();
      // Still here, with the failure shown: nothing was left staged silently.
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      expect(find.text(l10n.failureNotReady), findsOneWidget);
      expect(repository.staged, isNotNull);
      await tester.pump(const Duration(seconds: 4));

      // Locked again: still on the page, and Back tries the discard again.
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      expect(repository.calls.where((call) => call == 'discard'), hasLength(2));

      // Unlocked: the discard succeeds and only then does the page close.
      repository.discardFailure = null;
      await tapBack(tester);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
      expect(repository.staged, isNull);
    });

    testWidgets('Back leaves once the discard works again', (tester) async {
      await toWallets(tester);
      repository.discardFailure = const BackupMetadataNotReadyFailure();
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);

      repository.discardFailure = null;
      await tapBack(tester);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
      expect(repository.staged, isNull);
    });

    testWidgets('the account page cannot be left with the grant staged', (
      tester,
    ) async {
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await tapText(tester, l10n.continueAction);
      expect(find.text(l10n.accountTitle), findsOneWidget);
      repository.discardFailure = const BackupMetadataNotReadyFailure();

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text(l10n.accountTitle), findsOneWidget);
      // Choosing another account does not sign in over a staged grant either.
      await tester.tap(find.text(l10n.accountUseAnother.toUpperCase()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(repository.calls.where((call) => call == 'stage'), hasLength(1));

      repository.discardFailure = null;
      await tapBack(tester);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
    });

    testWidgets('a wallet-only confirmation stays while its discard fails', (
      tester,
    ) async {
      on();
      await pump(tester);
      await tapText(tester, l10n.changeWallets);
      await tapText(tester, l10n.continueAction);
      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);
      repository.discardFailure = const BackupMetadataNotReadyFailure();

      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);

      repository.discardFailure = null;
      await tapBack(tester);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
    });
  });

  group('a binding that fails without a discard', () {
    Future<void> toWallets(WidgetTester tester) async {
      await pump(tester);
      await tapText(tester, l10n.createBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
    }

    testWidgets('Continue retries the binding instead of returning silently', (
      tester,
    ) async {
      await toWallets(tester);
      repository.stageGroupsFailure = const BackupMetadataNotReadyFailure();
      await tester.tap(find.text(l10n.continueAction.toUpperCase()));
      await tester.pump();
      await tester.pump();
      expect(find.text(l10n.failureNotReady), findsOneWidget);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(repository.calls, isNot(contains('discard')));

      repository.stageGroupsFailure = null;
      await tapText(tester, l10n.continueAction);
      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);
      expect(
        repository.calls.where((call) => call == 'stageGroups'),
        hasLength(2),
      );
      await tapText(tester, l10n.turnOn);
      expect(repository.included, {'g'});
    });

    testWidgets('Back after the failure drops the staged choice', (
      tester,
    ) async {
      await toWallets(tester);
      repository.stageGroupsFailure = const BackupMetadataNotReadyFailure();
      await tester.tap(find.text(l10n.continueAction.toUpperCase()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));

      final gate = repository.discardGate = Completer<void>();
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      gate.complete();
      repository.discardGate = null;
      await tester.pumpAndSettle();
      expect(repository.calls, contains('discard'));
      expect(repository.staged, isNull);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
    });
  });

  group('a wallet edit that finds the access lost', () {
    testWidgets('reports it and lets the user choose the location again', (
      tester,
    ) async {
      on();
      repository.accessLostOnReuse = true;
      await pump(tester);
      await tapText(tester, l10n.changeWallets);
      await tapText(tester, l10n.continueAction);

      // No picker opened: the wallet edit asked for the granted location only.
      expect(repository.reselects, [false]);
      expect(
        find.text(l10n.barAccessRemoved(l10n.googleDrive)),
        findsOneWidget,
      );
      expect(find.text(l10n.tryAgain.toUpperCase()), findsNothing);
      await accessible(tester);

      await tapText(tester, l10n.chooseLocationAgain);
      expect(barTitle(l10n.whereToSave), findsOneWidget);
      expect(findHeader(l10n.whereToSave), findsOneWidget);
      expect(repository.reselects, [false], reason: 'still no picker');

      // Only the user's explicit choice of a location authorizes.
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      expect(repository.reselects, [false, true]);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
    });

    testWidgets('Back leaves the backup as it was', (tester) async {
      on();
      repository.accessLostOnReuse = true;
      await pump(tester);
      await tapText(tester, l10n.changeWallets);
      await tapText(tester, l10n.continueAction);
      await tapText(tester, l10n.back);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      await tapBack(tester);
      expect(label(l10n.statusUpToDate), findsOneWidget);
      expect(repository.reselects, [false]);
    });
  });

  group('managing', () {
    testWidgets('an up to date backup shows its facts and backs up now', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      on();
      await pump(tester);
      expect(label(l10n.statusUpToDate), findsOneWidget);
      expect(find.text(l10n.googleDrive), findsOneWidget);
      expect(find.text('Savings'), findsOneWidget);
      expect(
        tester
            .getSemantics(label(l10n.statusUpToDate))
            .getSemanticsData()
            .flagsCollection
            .isHeader,
        isTrue,
      );
      await accessible(tester);

      await tapText(tester, l10n.backUpNow);
      expect(repository.calls, contains('run'));
      handle.dispose();
    });

    testWidgets('changes waiting count wallets and can be retried', (
      tester,
    ) async {
      on();
      repository.pending = true;
      await pump(tester);
      expect(label(l10n.statusWaiting(1)), findsOneWidget);
      expect(find.textContaining('Savings'), findsWidgets);
      await accessible(tester);
      await tapText(tester, l10n.retry);
      expect(repository.calls, contains('run'));
    });

    testWidgets('a storage that cannot be reached is not a lost access', (
      tester,
    ) async {
      on();
      repository.actionReason = BackupActionReason.unavailable;
      await pump(tester);
      expect(label(l10n.statusUnavailable), findsOneWidget);
      expect(label(l10n.reconnect(l10n.googleDrive)), findsNothing);
      expect(label(l10n.retry), findsOneWidget);
    });

    for (final reason in [
      BackupActionReason.authorizationRequired,
      BackupActionReason.permissionRevoked,
    ]) {
      testWidgets('reconnecting chooses again for $reason', (tester) async {
        on();
        repository.actionReason = reason;
        await pump(tester);
        expect(label(l10n.actionNeeded), findsOneWidget);
        await tapText(tester, l10n.reconnect(l10n.googleDrive));
        expect(repository.reselects, [true]);
        expect(barTitle(l10n.confirmTitle), findsOneWidget);
        expect(findHeader(l10n.confirmTitle), findsOneWidget);
        await tapBack(tester);
        expect(repository.calls, isNot(contains('run')));
      });
    }

    testWidgets('a changed account needs a new choice before sending', (
      tester,
    ) async {
      on();
      repository.accountChanged = true;
      await pump(tester);
      expect(label(l10n.actionNeeded), findsOneWidget);
      expect(
        find.text(l10n.barAccessRemoved(l10n.googleDrive)),
        findsOneWidget,
      );
      await tapText(tester, l10n.reconnect(l10n.googleDrive));
      expect(barTitle(l10n.confirmTitle), findsOneWidget);
      expect(findHeader(l10n.confirmTitle), findsOneWidget);
      expect(repository.calls, isNot(contains('run')));
    });

    testWidgets('a removed folder is chosen again', (tester) async {
      repository
        ..destination = BackupDestination.folder
        ..included = {'g'}
        ..actionReason = BackupActionReason.permissionRevoked;
      await pump(
        tester,
        destinations: const [
          BackupDestination.googleDrive,
          BackupDestination.folder,
        ],
      );
      expect(
        find.text(l10n.barAccessRemoved(l10n.customLocation)),
        findsOneWidget,
      );
      await tapText(tester, l10n.chooseFolderAgain);
      expect(repository.reselects, [true]);
      expect(repository.staged, BackupDestination.folder);
    });

    testWidgets('a descriptor-ambiguous wallet is left out and explained', (
      tester,
    ) async {
      repository.others.add(_group('s', 'Joint account', ambiguous: true));
      repository
        ..destination = BackupDestination.googleDrive
        ..included = {'g', 's'};
      await pump(tester);
      expect(label(l10n.actionNeeded), findsOneWidget);
      expect(find.text(l10n.barSharedKey('Joint account')), findsOneWidget);
      await accessible(tester);
      await tapText(tester, l10n.learnMore);
      expect(find.text(l10n.sharedKeyBody), findsOneWidget);
    });

    testWidgets('changing the wallets reuses the granted location', (
      tester,
    ) async {
      on();
      await pump(tester);
      await tapText(tester, l10n.changeWallets);
      expect(find.text(l10n.locationKept(l10n.googleDrive)), findsOneWidget);
      await tapText(tester, l10n.continueAction);
      expect(repository.reselects, [false]);
      expect(find.text(l10n.saveChanges.toUpperCase()), findsOneWidget);
      await tapBack(tester);
      expect(repository.calls, contains('discard'));
      expect(repository.calls, isNot(contains('run')));
    });

    testWidgets('changing the location chooses again', (tester) async {
      on();
      await pump(tester);
      await tapText(tester, l10n.changeLocation);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      await tapText(tester, l10n.continueAction);
      expect(repository.reselects, [true]);
      await tapBack(tester);
    });

    testWidgets('a cancelled choice keeps the old location and the intent', (
      tester,
    ) async {
      on();
      await pump(tester);
      await tapText(tester, l10n.changeLocation);
      await tapText(tester, l10n.googleDrive);
      repository.failConfigure = true;
      await tapText(tester, l10n.continueAction);
      expect(repository.reselects, [true]);
      expect(
        find.text(
          '${l10n.authFailed(l10n.googleDrive)} '
          '${l10n.backupsStillGoTo(l10n.googleDrive)}',
        ),
        findsOneWidget,
      );

      repository.failConfigure = false;
      await tapText(tester, l10n.tryAgain);
      await tapText(tester, l10n.accountUse);
      expect(repository.reselects, [true, true]);
      expect(find.text(l10n.chooseWhatToBackUp), findsOneWidget);
      await tapBack(tester);
    });

    testWidgets('turning off keeps the files unless the box is ticked', (
      tester,
    ) async {
      on();
      await pump(tester);
      await tapText(tester, l10n.turnOff);
      expect(find.text(l10n.turnOffKept(l10n.googleDrive)), findsOneWidget);
      await accessible(tester);
      await tester.tap(find.text(l10n.turnOff).last);
      // The page behind shows its loading bar until the host closes it.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(repository.configured?.destination, isNull);
      expect(repository.configured?.delete, isFalse);
      expect(closed, 1);
    });

    testWidgets('deleting the files is an explicit option', (tester) async {
      on();
      await pump(tester);
      await tapText(tester, l10n.turnOff);
      await tapText(tester, l10n.alsoDeleteFiles);
      expect(find.text(l10n.turnOffDeleted(l10n.googleDrive)), findsOneWidget);
      await tester.tap(find.text(l10n.turnOff).last);
      // The page behind shows its loading bar until the host closes it.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(repository.configured?.delete, isTrue);
    });

    testWidgets('cancelling the turn-off changes nothing', (tester) async {
      on();
      await pump(tester);
      await tapText(tester, l10n.turnOff);
      await tapText(tester, l10n.cancel);
      expect(repository.configured, isNull);
      expect(closed, 0);
    });

    testWidgets('notes left out as secrets are counted, never shown', (
      tester,
    ) async {
      on();
      repository.excluded = 2;
      await pump(tester);
      expect(find.text(l10n.excludedRecords(2)), findsOneWidget);
    });
  });

  group('restoring', () {
    testWidgets('on a new phone restore needs no activation', (tester) async {
      await pump(tester);
      await tapText(tester, l10n.restoreBackup);
      expect(barTitle(l10n.restoreFromTitle), findsOneWidget);
      expect(findHeader(l10n.restoreFromTitle), findsOneWidget);
      // Nothing is preselected: Continue is disabled.
      await tester.tap(
        find.text(l10n.continueAction.toUpperCase()),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(repository.calls, ['status']);
      await accessible(tester);

      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      expect(repository.calls, contains('discover:googleDrive'));
      expect(repository.calls, isNot(contains('configure')));
      expect(repository.calls, isNot(contains('include')));
      expect(repository.calls, isNot(contains('run')));
    });

    testWidgets('restoring never changes the configured location', (
      tester,
    ) async {
      on();
      repository.found = [backup()];
      await pump(tester);
      await tapText(tester, l10n.restore);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      await tapBack(tester);
      await tapBack(tester);
      expect(repository.destination, BackupDestination.googleDrive);
      expect(repository.included, {'g'});
      expect(repository.configured, isNull);
      expect(repository.calls, isNot(contains('stage')));
      expect(label(l10n.statusUpToDate), findsOneWidget);
    });

    testWidgets('no match explains how to import the wallet first', (
      tester,
    ) async {
      await pump(tester);
      await tapText(tester, l10n.restoreBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      expect(barTitle(l10n.restoreNoneTitle), findsOneWidget);
      expect(findHeader(l10n.restoreNoneTitle), findsOneWidget);
      expect(find.text(l10n.restoreNone(l10n.googleDrive)), findsOneWidget);
      await accessible(tester);
      await tapText(tester, l10n.chooseAnotherLocation);
      expect(barTitle(l10n.restoreFromTitle), findsOneWidget);
      expect(findHeader(l10n.restoreFromTitle), findsOneWidget);
    });

    testWidgets(
      'a failed discovery says only that files could not be checked',
      (tester) async {
        repository.failDiscover = true;
        await pump(tester);
        await tapText(tester, l10n.restoreBackup);
        await tapText(tester, l10n.googleDrive);
        await continueLocation(tester);
        expect(barTitle(l10n.restoreCheckFailedTitle), findsOneWidget);
        expect(findHeader(l10n.restoreCheckFailedTitle), findsOneWidget);
        expect(find.text(l10n.restoreCheckFailed), findsOneWidget);
        await accessible(tester);
      },
    );

    testWidgets('a descriptor-ambiguous backup cannot be restored separately', (
      tester,
    ) async {
      repository.found = [
        backup(group: _group('s', 'Joint account', ambiguous: true)),
      ];
      await pump(tester);
      await tapText(tester, l10n.restoreBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      await tapText(tester, 'Joint account');
      await tapText(tester, l10n.continueAction);
      expect(barTitle(l10n.restoreCantTitle), findsOneWidget);
      expect(findHeader(l10n.restoreCantTitle), findsOneWidget);
      expect(find.text(l10n.restoreCant), findsOneWidget);
    });

    /// Drives the UI to the restore preview of the found backup.
    Future<void> toPreview(
      WidgetTester tester, {
      VoidCallback? onRestoreCompleted,
    }) async {
      repository.found = [backup()];
      await pump(
        tester,
        startInRestore: onRestoreCompleted != null,
        onRestoreCompleted: onRestoreCompleted,
      );
      if (onRestoreCompleted == null) await tapText(tester, l10n.restoreBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      expect(barTitle(l10n.backupsFound), findsOneWidget);
      expect(findHeader(l10n.backupsFound), findsOneWidget);
      // Nothing is selected, so there is no preview to open.
      await tester.tap(
        find.text(l10n.continueAction.toUpperCase()),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(barTitle(l10n.restorePreviewTitle), findsNothing);
      expect(findHeader(l10n.restorePreviewTitle), findsNothing);
      await accessible(tester);
      await tapText(tester, 'Savings');
      await tapText(tester, l10n.continueAction);
      expect(barTitle(l10n.restorePreviewTitle), findsOneWidget);
      expect(findHeader(l10n.restorePreviewTitle), findsOneWidget);
    }

    testWidgets('the header names the picked folder', (tester) async {
      repository.found = [
        DiscoveredBackup(
          group: repository.group,
          destination: BackupDestination.folder,
          storedAt: DateTime.utc(2026, 11, 1),
          locationName: 'Documents',
          content: BackupContent(
            labels: LabelsSnapshot(
              records: const [],
              unattributedCount: 0,
              skippedCount: 0,
            ),
            wallets: const [],
            derivations: const [],
          ),
          scope: secrets.live,
        ),
      ];
      await pump(
        tester,
        destinations: const [
          BackupDestination.googleDrive,
          BackupDestination.folder,
        ],
      );
      await tapText(tester, l10n.restoreBackup);
      await tapText(tester, l10n.customLocation);
      await tapText(tester, l10n.continueAction);

      expect(find.text(l10n.inPlace('Documents')), findsOneWidget);
      expect(find.text(l10n.inPlace(l10n.customLocation)), findsNothing);
    });

    testWidgets('a folder without a name falls back to the provider', (
      tester,
    ) async {
      repository.found = [backup()];
      await pump(tester);
      await tapText(tester, l10n.restoreBackup);
      await tapText(tester, l10n.googleDrive);
      await tapText(tester, l10n.continueAction);
      expect(find.text(l10n.inPlace(l10n.googleDrive)), findsOneWidget);
    });

    testWidgets('Back from the preview returns to the found backups', (
      tester,
    ) async {
      await toPreview(tester);
      await tapBack(tester);
      expect(barTitle(l10n.backupsFound), findsOneWidget);
      expect(findHeader(l10n.backupsFound), findsOneWidget);
      expect(
        repository.calls.where((c) => c.startsWith('discover')),
        hasLength(1),
      );
    });

    testWidgets(
      'each difference keeps this phone unless the backup is chosen',
      (tester) async {
        const conflict = LabelConflict(
          chain: BackupLabelChain.bitcoin,
          type: BackupLabelType.addr,
          ref: 'Transaction 1',
          localLabel: 'Coffee',
          incomingLabel: 'Coffee shop',
        );
        labels.conflicts = [conflict];
        final handle = tester.ensureSemantics();
        await toPreview(tester);
        bool? chosen(String title) =>
            tester
                .getSemantics(find.bySemanticsLabel(RegExp('^$title')))
                .getSemanticsData()
                .flagsCollection
                .isSelected ==
            Tristate.isTrue;
        expect(chosen(l10n.keepLocal('Coffee')), isTrue);
        expect(chosen(l10n.useBackup('Coffee shop')), isFalse);
        expect(find.text(l10n.differentCount(1)), findsOneWidget);
        await accessible(tester);

        await tapText(tester, l10n.useBackup('Coffee shop'));
        expect(chosen(l10n.useBackup('Coffee shop')), isTrue);
        expect(chosen(l10n.keepLocal('Coffee')), isFalse);
        await tapText(tester, l10n.restore);
        expect(
          labels.applied?.resolutions[conflict],
          ConflictResolution.useBackup,
        );
        handle.dispose();
      },
    );

    const conflicts = [
      LabelConflict(
        chain: BackupLabelChain.bitcoin,
        type: BackupLabelType.addr,
        ref: 'Transaction 1',
        localLabel: 'Coffee',
        incomingLabel: 'Coffee shop',
      ),
      LabelConflict(
        chain: BackupLabelChain.bitcoin,
        type: BackupLabelType.addr,
        ref: 'Transaction 2',
        localLabel: 'Rent',
        incomingLabel: 'Rent November',
      ),
    ];

    testWidgets(
      'a preview with nothing to change says so, and still restores',
      (tester) async {
        labels.unchanged = 4;
        await toPreview(tester);

        expect(find.text(l10n.restoreNothingToChange), findsOneWidget);
        expect(find.text(l10n.restoreEmptyBackup), findsNothing);
        expect(find.text(l10n.labelsToAdd(0)), findsNothing);
        await accessible(tester);
        // Restore stays available: wallet names and derived accounts come back.
        final restore = tester.widget<BullButton>(
          find.widgetWithText(BullButton, l10n.restore.toUpperCase()),
        );
        expect(restore.onPressed, isNotNull);
        await tapText(tester, l10n.restore);
        expect(find.text(l10n.restoredTitle), findsOneWidget);
      },
    );

    testWidgets('a backup without labels says it has none', (tester) async {
      await toPreview(tester);
      expect(find.text(l10n.restoreEmptyBackup), findsOneWidget);
      expect(find.text(l10n.restoreNothingToChange), findsNothing);
    });

    testWidgets('the note is not shown when a difference needs a choice', (
      tester,
    ) async {
      labels.conflicts = const [
        LabelConflict(
          chain: BackupLabelChain.bitcoin,
          type: BackupLabelType.addr,
          ref: 'Transaction 1',
          localLabel: 'Coffee',
          incomingLabel: 'Coffee shop',
        ),
      ];
      await toPreview(tester);
      expect(find.text(l10n.restoreNothingToChange), findsNothing);
      expect(find.text(l10n.restoreEmptyBackup), findsNothing);
      expect(find.text(l10n.differentCount(1)), findsOneWidget);
    });

    testWidgets('the result counts every difference left as on this phone', (
      tester,
    ) async {
      labels.conflicts = conflicts;
      await toPreview(tester);
      // Only the first difference is tapped; the second keeps its default.
      await tapText(tester, l10n.keepLocal('Coffee'));
      await tapText(tester, l10n.restore);

      expect(find.text(l10n.differencesKept(2)), findsOneWidget);
    });

    testWidgets(
      'a difference resolved with the backup is not counted as kept',
      (tester) async {
        labels.conflicts = conflicts;
        await toPreview(tester);
        await tapText(tester, l10n.useBackup('Coffee shop'));
        await tapText(tester, l10n.restore);

        expect(find.text(l10n.differencesKept(1)), findsOneWidget);
        expect(find.text(l10n.differencesKept(2)), findsNothing);
      },
    );

    testWidgets('no kept count when every difference takes the backup', (
      tester,
    ) async {
      labels.conflicts = conflicts;
      await toPreview(tester);
      await tapText(tester, l10n.useBackup('Coffee shop'));
      await tapText(tester, l10n.useBackup('Rent November'));
      await tapText(tester, l10n.restore);

      expect(find.textContaining('kept as on this phone'), findsNothing);
    });

    testWidgets('a labels step that failed reports nothing as kept', (
      tester,
    ) async {
      labels.conflicts = conflicts;
      labels.failApply = true;
      await toPreview(tester);
      await tapText(tester, l10n.restore);

      expect(find.text(l10n.restoredPartialTitle), findsOneWidget);
      expect(find.textContaining('kept as on this phone'), findsNothing);
    });

    testWidgets('the preview reports fields filtered while reading', (
      tester,
    ) async {
      excludedInFile = 3;
      await toPreview(tester);
      expect(find.text(l10n.restoreFilteredFields(3)), findsOneWidget);
      expect(find.text(l10n.excludedRecords(3)), findsNothing);
      await tapText(tester, l10n.restore);
      expect(find.text(l10n.restoreFilteredFields(3)), findsOneWidget);
    });

    testWidgets('zero read-time filtered fields are not reported', (
      tester,
    ) async {
      await toPreview(tester);
      expect(find.text(l10n.restoreFilteredFields(0)), findsNothing);
      await tapText(tester, l10n.restore);
      expect(find.text(l10n.restoreFilteredFields(0)), findsNothing);
    });

    testWidgets(
      'accounts missing from this phone are not reported as filtered',
      (tester) async {
        repository.found = [backup(unmatchedAccounts: 2)];
        await pump(tester);
        await tapText(tester, l10n.restoreBackup);
        await tapText(tester, l10n.googleDrive);
        await continueLocation(tester);
        await tapText(tester, 'Savings');
        await tapText(tester, l10n.continueAction);
        await tapText(tester, l10n.restore);

        expect(find.text(l10n.restoredPartialTitle), findsOneWidget);
        expect(find.text(l10n.restoreUnmatchedAccounts(2)), findsOneWidget);
        expect(find.textContaining('recovery phrase'), findsNothing);
      },
    );

    testWidgets('filtered reference and text never appear in restore pages', (
      tester,
    ) async {
      const phrase =
          'abandon abandon abandon abandon abandon abandon '
          'abandon abandon abandon abandon abandon about';
      final content = sanitizeContent(
        BackupContent(
          labels: LabelsSnapshot(
            records: [
              BackupLabelRecord(
                chain: BackupLabelChain.bitcoin,
                type: BackupLabelType.addr,
                ref: 'reference $phrase',
                label: phrase,
              ),
            ],
            unattributedCount: 0,
            skippedCount: 0,
          ),
          wallets: const [],
          derivations: const [],
        ),
      );
      repository.found = [backup(content: content)];
      await pump(tester);
      await tapText(tester, l10n.restoreBackup);
      await tapText(tester, l10n.googleDrive);
      await continueLocation(tester);
      await tapText(tester, 'Savings');
      await tapText(tester, l10n.continueAction);
      expect(find.text(l10n.restoreFilteredFields(2)), findsOneWidget);
      expect(find.textContaining(phrase), findsNothing);
      await tapText(tester, l10n.restore);
      expect(find.text(l10n.restoreFilteredFields(2)), findsOneWidget);
      expect(find.textContaining(phrase), findsNothing);
    });

    /// Drives the UI to the result page of a backup with one apply.
    Future<void> restoreOnce(WidgetTester tester) async {
      await toPreview(tester);
      await tapText(tester, l10n.restore);
    }

    testWidgets(
      'retrying recomputes the plan and applies again: two effective calls',
      (tester) async {
        labels.failApply = true;
        secrets.report = _secretsReport(added: 2);
        await restoreOnce(tester);

        // The first apply: Secrets wrote, Labels failed.
        expect(secrets.restored, hasLength(1));
        expect(labels.applies, 1);
        expect(find.text(l10n.restoredPartialTitle), findsOneWidget);
        expect(find.text(l10n.restoreLabelsFailed), findsOneWidget);
        expect(find.text(l10n.registryRestored(2)), findsOneWidget);

        // The user retries from the result: the plan is recomputed, both
        // owners are asked again, and this time it completes.
        labels.failApply = false;
        await tapText(tester, l10n.retryRestore);
        expect(labels.previews, 2, reason: 'the plan is recomputed');
        expect(secrets.restored, hasLength(2));
        expect(labels.applies, 2);
        expect(find.text(l10n.restoredTitle), findsOneWidget);
        expect(find.text(l10n.retryRestore.toUpperCase()), findsNothing);
      },
    );

    testWidgets(
      'a failed Secrets step is its own warning, never a failed freeze',
      (tester) async {
        secrets.failRestore = true;
        await restoreOnce(tester);

        expect(find.text(l10n.restoredPartialTitle), findsOneWidget);
        expect(find.text(l10n.restoreSecretsFailed), findsOneWidget);
        expect(find.text(l10n.freezeFailed(1)), findsNothing);
        expect(find.text(l10n.freezePending(1)), findsNothing);
        // A generic retry, not the freezes one.
        expect(find.text(l10n.retryRestore.toUpperCase()), findsOneWidget);
        expect(find.text(l10n.retryFreezes.toUpperCase()), findsNothing);
        // Labels did succeed and are reported as such.
        expect(find.text(l10n.restoredAmounts(3, 0)), findsOneWidget);
      },
    );

    testWidgets(
      'a refused BIP85 list never ends on the complete success page',
      (tester) async {
        secrets.report = _secretsReport(refused: true);
        await restoreOnce(tester);

        expect(find.text(l10n.restoredTitle), findsNothing);
        expect(find.text(l10n.restoredPartialTitle), findsOneWidget);
        expect(find.text(l10n.restoreRegistryRefused), findsOneWidget);
        expect(find.text(l10n.retryRestore.toUpperCase()), findsOneWidget);
      },
    );

    testWidgets('ignored secret-shaped fields make the result partial', (
      tester,
    ) async {
      excludedInFile = 3;
      await restoreOnce(tester);
      expect(find.text(l10n.restoredPartialTitle), findsOneWidget);
      expect(find.text(l10n.restoreFilteredFields(3)), findsOneWidget);
      expect(find.text(l10n.restoredTitle), findsNothing);
    });

    testWidgets('a report is never published after the session ended', (
      tester,
    ) async {
      labels.onApply = () => secrets.reopen();
      secrets.report = _secretsReport(added: 2);
      await restoreOnce(tester);

      expect(labels.applies, 1);
      expect(find.text(l10n.restoredTitle), findsNothing);
      expect(find.text(l10n.restoredPartialTitle), findsNothing);
      expect(find.text(l10n.failureScopeChanged), findsOneWidget);
    });

    testWidgets('a complete restore reports what was written', (tester) async {
      secrets.report = _secretsReport(added: 4, labels: 1);
      await restoreOnce(tester);

      expect(find.text(l10n.restoredTitle), findsOneWidget);
      expect(find.text(l10n.registryRestored(4)), findsOneWidget);
      expect(find.text(l10n.walletsRestored(1)), findsOneWidget);
      expect(find.text(l10n.retryRestore.toUpperCase()), findsNothing);
      await accessible(tester);
      await tapText(tester, l10n.done);
      expect(closed, 1, reason: 'not configured: back to the settings');
    });

    for (final partial in [false, true]) {
      testWidgets(
        'direct restore Done returns completion only on success ($partial)',
        (tester) async {
          labels.failApply = partial;
          var completed = 0;
          await toPreview(tester, onRestoreCompleted: () => completed++);
          await tapText(tester, l10n.restore);
          expect(completed, 0);
          await tapText(tester, l10n.done);
          expect(completed, partial ? 0 : 1);
          expect(closed, partial ? 1 : 0);
        },
      );
    }
  });

  testWidgets('the journey is translated in French', (tester) async {
    await pump(tester, locale: const Locale('fr'));
    expect(label(french.createBackup), findsOneWidget);
    expect(label(french.restoreBackup), findsOneWidget);
    expect(french.confirmTitle, isNot(l10n.confirmTitle));
    expect(french.restoreSecretsFailed, isNot(l10n.restoreSecretsFailed));
    await accessible(tester);

    await tapText(tester, french.createBackup);
    await tapText(tester, french.googleDrive);
    await tapText(tester, french.continueAction);
    await tapText(tester, french.accountUse);
    await tapText(tester, french.continueAction);
    expect(find.text(french.turnOn.toUpperCase()), findsOneWidget);
    await accessible(tester);
  });

  testWidgets('the management page is accessible in French', (tester) async {
    on();
    await pump(tester, locale: const Locale('fr'));
    expect(label(french.statusUpToDate), findsOneWidget);
    expect(french.metadataBackupBar, 'Sauvegarde des métadonnées');
    expect(barTitle(french.metadataBackupBar), findsOneWidget);
    expect(findHeader(french.metadataBackupBar), findsOneWidget);
    await accessible(tester);
  });

  test('the entry separates the live status from localized details', () {
    ({String status, String? detail}) label(
      BackupSummary summary, [
      String locale = 'en',
    ]) => backupSummaryRow(
      lookupBackupMetadataLocalizations(Locale(locale)),
      summary,
      locale,
    );
    expect(label(BackupSummary.off), (status: l10n.off, detail: null));
    expect(
      label(
        const BackupSummary(
          enabled: true,
          destination: BackupDestination.folder,
        ),
      ),
      (
        status: l10n.summaryEnabled,
        detail: l10n.summaryDetailsNoBackup(l10n.customLocation),
      ),
    );
    final at = DateTime.now().toUtc();
    final line = label(
      BackupSummary(
        enabled: true,
        destination: BackupDestination.googleDrive,
        lastDurableBackup: at,
      ),
    );
    expect(line.status, 'On');
    expect(line.detail, startsWith('Google Drive · Last backup '));
    final translated = label(
      BackupSummary(
        enabled: true,
        destination: BackupDestination.folder,
        lastDurableBackup: at,
      ),
      'fr',
    );
    expect(translated.status, 'Activée');
    expect(
      translated.detail,
      startsWith('Emplacement personnalisé · Dernière sauvegarde '),
    );
    // A folder is named; without a name the provider stands in.
    expect(
      label(
        BackupSummary(
          enabled: true,
          destination: BackupDestination.folder,
          accountName: 'Documents',
          lastDurableBackup: at,
        ),
      ).detail,
      startsWith('Documents · Last backup '),
    );
    expect(
      label(
        const BackupSummary(
          enabled: true,
          destination: BackupDestination.folder,
          accountName: ' ',
        ),
      ).detail,
      l10n.summaryDetailsNoBackup(l10n.customLocation),
    );
    expect(
      label(
        const BackupSummary(
          enabled: true,
          destination: BackupDestination.googleDrive,
          accountName: 'you@example.com',
        ),
      ).detail,
      l10n.summaryDetailsNoBackup(l10n.googleDrive),
    );
  });

  test('a moment is a time today and a date and time another day', () {
    final now = DateTime(2026, 11, 30, 12);
    expect(
      formatBackupMoment('en', DateTime(2026, 11, 30, 22, 41), now: now),
      matches(RegExp(r'10:41\sPM')),
    );
    expect(
      formatBackupMoment('fr', DateTime(2026, 11, 30, 22, 41), now: now),
      '22:41',
    );
    expect(
      formatBackupMoment('en', DateTime(2026, 11, 28, 21, 15), now: now),
      contains('Nov 28, 2026'),
    );
  });
}
