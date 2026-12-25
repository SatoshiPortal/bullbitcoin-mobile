import 'dart:async';
import 'dart:io';

import 'package:bull_reporting/bull_reporting.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullBrandAssets, BullListRow, BullSwitch;
import 'package:legacy_storage/app_database.dart' show SqliteDatabase;
import 'package:bull_recoverbull/bull_recoverbull.dart'
    show recoverBullDefaultServerUrl;
import 'package:drift/native.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:preferences/preferences.dart';
import 'package:preferences/migration.dart';
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wizard/wizard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late NativeFileGate gate;
  late File ownerFile;
  late LegacySourceStore<SqliteDatabase> source;
  late DatabaseKeys keys;
  late RuntimeAdmission admission;
  late SqliteDatabase legacy;
  late Preferences preferences;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('preferences-routing-');
    FakeSecureStoragePlatform().install();
    keys = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => directory.path,
    ).databaseKeys(module: 'preferences');
    gate = NativeFileGate(File('${directory.path}/gate'));
    ownerFile = File('${directory.path}/preferences.sqlite');
    source = LegacySourceStore(
      source: LegacySource(File('${directory.path}/legacy.sqlite'), 16),
      create: SqliteDatabase.new,
    );
    final seed = SqliteDatabase(NativeDatabase(source.source.file));
    await seed.customSelect('SELECT * FROM settings').get();
    await seed.customStatement(
      "UPDATE settings SET environment='testnet',is_superuser=1,is_dev_mode_enabled=1,exchange_testnet_basic_auth_username='synthetic-user',exchange_testnet_basic_auth_password='synthetic-password'",
    );
    await seed.close();
    final exclusive = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    final participant = PreferencesImport(
      file: ownerFile,
      defaultRecoverBullServerUrl: recoverBullDefaultServerUrl,
      testingKeys: keys,
    );
    final owner = (await participant.prepare(
      exclusive,
      OwnerOrigin.legacy,
    ) as Ok<PreparedOwner, LegacyImportFailure>).value;
    expect(await owner.importLegacy(source.source), isA<Ok>());
    await exclusive.close();
    admission = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    legacy = await source.open(admission);
    preferences = (await PreferencesTesting.open(
      file: ownerFile,
      admission: admission,
      keys: keys,
    ) as Ok<Preferences, PreferencesFailure>).value;
  });
  tearDown(() async {
    await preferences.close();
    await admission.close();
    await directory.delete(recursive: true);
  });

  test('owner writes never reach the stale legacy preferences', () async {
    final before =
        (await legacy.customSelect('SELECT * FROM settings').getSingle()).data;
    expect(await preferences.setEnvironment(Environment.mainnet), isA<Ok>());
    expect(await preferences.setCurrency('EUR'), isA<Ok>());
    expect(
      (await legacy.customSelect('SELECT * FROM settings').getSingle()).data,
      before,
    );
    expect(
      (await preferences.readCurrency() as Ok<String, PreferencesFailure>)
          .value,
      'EUR',
    );
  });

  test('owner readers do not depend on the legacy settings row', () async {
    await legacy.customStatement('DELETE FROM settings');
    expect(
      await preferences.fetch(),
      isA<Ok<SettingsEntity, PreferencesFailure>>().having(
        (result) => result.value.environment,
        'owner environment',
        Environment.testnet,
      ),
    );
  });

  test(
    'display watcher sees owner updates without changing legacy settings',
    () async {
      final updates = StreamIterator(preferences.watchDisplayPreferences());
      addTearDown(updates.cancel);
      expect(await updates.moveNext(), isTrue);
      expect(await preferences.setCurrency('JPY'), isA<Ok>());
      expect(await updates.moveNext(), isTrue);
      expect(
        updates.current,
        isA<Ok<AmountDisplayPreferences, PreferencesFailure>>().having(
          (r) => r.value.currencyCode,
          'currency',
          'JPY',
        ),
      );
      expect(
        (await legacy.customSelect('SELECT currency FROM settings').getSingle())
            .read<String>('currency'),
        'USD',
      );
    },
  );

  test('wizard commits touched fields only to owner', () async {
    SharedPreferences.setMockInitialValues({
      'wizard_pending_version': 1,
      'wizard_pending_currency': 'CAD',
      'wizard_pending_error_reporting': false,
    });
    final wizard = WizardFeature.mount();
    final exchange = Exchange.open(
      mainnetEndpoint: Uri.https('mainnet.invalid'),
      testnetEndpoint: Uri.https('testnet.invalid'),
      readSession: () async => const Err(ExchangeNotAuthenticatedFailure()),
    );
    expect(
      await wizard.applyPendingChoices(
        preferences: preferences,
        exchange: exchange,
      ),
      isA<Ok<bool, WizardFailure>>().having(
        (result) => result.value,
        'reporting veto',
        isTrue,
      ),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('wizard_pending_currency'), isFalse);
    expect(prefs.getInt('wizard_completed_version'), 1);
    expect(
      (await preferences.readCurrency() as Ok<String, PreferencesFailure>)
          .value,
      'CAD',
    );
    expect(
      (await legacy.customSelect('SELECT currency FROM settings').getSingle())
          .read<String>('currency'),
      'USD',
    );
  });

  test(
    'a restored opt-in cannot override the migrated reporting setting',
    () async {
      SharedPreferences.setMockInitialValues({
        'error_reporting_consent': true,
        'wizard_pending_version': 1,
        'wizard_pending_error_reporting': true,
      });
      var starts = 0;
      Report.sdkForTesting = (start: (_) async => starts++, close: () async {});
      addTearDown(() async {
        await Report.updateConsent(false);
        Report.sdkForTesting = null;
      });
      final wizard = WizardFeature.mount();
      final exchange = Exchange.open(
        mainnetEndpoint: Uri.https('mainnet.invalid'),
        testnetEndpoint: Uri.https('testnet.invalid'),
        readSession: () async => const Err(ExchangeNotAuthenticatedFailure()),
      );
      final applied = await wizard.applyPendingChoices(
        preferences: preferences,
        exchange: exchange,
      );
      expect(applied.fold((value) => value, (_) => null), isFalse);
      await Report.startAtBoot(
        dsn: 'https://public@example.invalid/1',
        vetoed: applied.fold((value) => value, (_) => true),
        readAuthoritativeConsent: () async =>
            switch (await preferences.fetch()) {
              Ok(:final value) => value.isErrorReportingEnabled,
              Err() => fail('Migrated Preferences must be readable'),
            },
      );
      expect(starts, 0);
      expect(Report.consent, isFalse);
    },
  );

  testWidgets('a fresh opt-in starts only after migrated SQLite confirms it', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    final events = <String>[];
    Report.sdkForTesting = (
      start: (_) async => events.add('SDK start'),
      close: () async {},
    );
    addTearDown(() async {
      await Report.updateConsent(false);
      Report.sdkForTesting = null;
    });
    final wizard = WizardFeature.mount();
    final startup = wizard.runIfNeeded(
      notificationChannelId: 'payments',
      exchangeAllowed: false,
      branding: const WizardBranding(logo: BullBrandAssets.lightLogo),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('GET STARTED'));
    await tester.pumpAndSettle();
    final reports = find.descendant(
      of: find.ancestor(
        of: find.text('Crash reports'),
        matching: find.byType(BullListRow),
      ),
      matching: find.byType(BullSwitch),
    );
    expect(tester.widget<BullSwitch>(reports).value, isFalse);
    await tester.ensureVisible(reports);
    await tester.tap(reports);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SKIP'));
    await tester.pumpAndSettle();
    expect(await startup, isA<Ok<WizardRun, WizardFailure>>());
    expect(events, isEmpty);
    await tester.runAsync(() async {
      final exchange = Exchange.open(
        mainnetEndpoint: Uri.https('mainnet.invalid'),
        testnetEndpoint: Uri.https('testnet.invalid'),
        readSession: () async => const Err(ExchangeNotAuthenticatedFailure()),
      );
      final applied = await wizard.applyPendingChoices(
        preferences: preferences,
        exchange: exchange,
      );
      expect(applied.fold((value) => value, (_) => null), isFalse);
      expect(events, isEmpty);
      await Report.startAtBoot(
        dsn: 'https://public@example.invalid/1',
        vetoed: applied.fold((value) => value, (_) => true),
        readAuthoritativeConsent: () async {
          final result = await preferences.fetch();
          final enabled = result.fold(
            (value) => value.isErrorReportingEnabled,
            (_) => fail('Migrated Preferences must be readable'),
          );
          expect(enabled, isTrue);
          events.add('SQLite confirmed');
          return enabled;
        },
      );
    });
    expect(events, ['SQLite confirmed', 'SDK start']);
  });

  test(
    'a paused listener does not delay close; the lease covers the store',
    () async {
      final paused = preferences.currencyChangeStream.listen((_) {})..pause();
      addTearDown(paused.cancel);
      await preferences.close().timeout(const Duration(seconds: 1));
      await expectLater(
        gate.acquire(exclusive: true, timeout: Duration.zero),
        throwsA(isA<LifecycleException>()),
      );
      await admission.close();
      final next = await gate.acquire(exclusive: true, timeout: Duration.zero);
      await next.close();
    },
  );

  test(
    'RecoverBull reads owned history even after legacy projection changes',
    () async {
      final server = Uri.parse(recoverBullDefaultServerUrl);
      final before = await preferences.recoverBull.read(
        server: server,
        inheritsHistoricalConsent: true,
      );
      expect(before, isA<Ok>());
      await legacy.customStatement(
        "UPDATE recoverbull SET url='https://changed-legacy.invalid',is_permission_granted=1",
      );
      final after = await preferences.recoverBull.read(
        server: server,
        inheritsHistoricalConsent: true,
      );
      expect(
        after.fold((value) => value, (_) => null),
        before.fold((value) => value, (_) => null),
      );
    },
  );

  test(
    'RecoverBull consent is keyed by the server URL, not the network',
    () async {
      final defaultServer = Uri.parse(recoverBullDefaultServerUrl);
      final regtestServer = Uri.parse('http://regtest.example.onion');
      expect(
        await preferences.recoverBull.setPermission(
          true,
          server: defaultServer,
          environment: Environment.testnet,
        ),
        isA<Ok<void, PreferencesFailure>>(),
      );
      expect(
        (await preferences.recoverBull.read(
          server: regtestServer,
          inheritsHistoricalConsent: false,
        ) as Ok<bool?, PreferencesFailure>).value,
        isFalse,
      );
      // A network that is not active cannot record consent.
      expect(
        await preferences.recoverBull.setPermission(
          true,
          server: regtestServer,
          environment: Environment.regtest,
        ),
        isA<Err<void, PreferencesFailure>>().having(
          (result) => result.failure,
          'inactive regtest environment',
          isA<PreferencesContextChangedFailure>(),
        ),
      );
      expect(await preferences.setEnvironment(Environment.regtest), isA<Ok>());
      expect(
        await preferences.recoverBull.setPermission(
          true,
          server: regtestServer,
          environment: Environment.regtest,
        ),
        isA<Ok<void, PreferencesFailure>>(),
      );
      expect(await preferences.setEnvironment(Environment.testnet), isA<Ok>());
      expect(
        await preferences.recoverBull.setPermission(
          false,
          server: defaultServer,
          environment: Environment.testnet,
        ),
        isA<Ok<void, PreferencesFailure>>(),
      );
      // The regtest server's decision is untouched by the default server's.
      expect(
        (await preferences.recoverBull.read(
          server: regtestServer,
          inheritsHistoricalConsent: false,
        ) as Ok<bool?, PreferencesFailure>).value,
        isTrue,
      );
      expect(
        (await preferences.recoverBull.read(
          server: defaultServer,
          inheritsHistoricalConsent: true,
        ) as Ok<bool?, PreferencesFailure>).value,
        isFalse,
      );
    },
  );
}
