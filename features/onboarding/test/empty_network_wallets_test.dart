import 'dart:async';

import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullFadingLinearProgress,
        BullListGroup,
        BullListRow,
        BullNotice,
        BullSpacing;
import 'package:onboarding/onboarding.dart' show OnboardingLocalizations;
import 'package:primitives/primitives.dart' show Err, NetworkEnv, Ok, Result;
import 'package:preferences/preferences.dart';
import 'package:provisioning/provisioning.dart';
import 'package:onboarding/setup.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

class _Settings extends Mock implements Preferences {}

class _References extends Mock implements WalletInventory {}

class _Defaults extends Mock implements DefaultWalletProvisioning {}

void main() {
  testWidgets('regtest retries and reuses the chosen fingerprint once', (
    tester,
  ) async {
    FakeSecureStoragePlatform().install();
    final secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => '/tmp',
    );
    final fixture = await tester.runAsync(() async {
      final result = await secrets.import(
        words: bip39.Mnemonic(
          List.filled(16, 0),
          bip39.Language.english,
        ).sentence.split(' '),
        language: bip39.Language.english,
      );
      return (result as Ok<Secret, SecretFailure>).value;
    });
    if (fixture == null) throw StateError('Fixture secret missing');
    registerFallbackValue(fixture);
    final settings = _Settings();
    var settingsReads = 0;
    when(settings.readDeveloperEnvironment).thenAnswer((_) async {
      if (settingsReads++ == 0) return const Err(PreferencesReadFailure());
      return const Ok((
        environment: Environment.regtest,
        isSuperuser: true,
        isDevModeEnabled: true,
      ));
    });
    final inventory = _References();
    when(inventory.referencedFingerprints)
        .thenAnswer((_) async => Ok([fixture.id]));
    final defaults = _Defaults();
    var attempts = 0;
    when(
      () => defaults.execute(
        expectedNetwork: NetworkEnv.regtest,
        secret: any(named: 'secret'),
      ),
    ).thenAnswer(
      (_) async => attempts++ == 0
          ? const Err(DefaultWalletBackupRequiredFailure())
          : const Ok([]),
    );
    var ready = 0;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: OnboardingLocalizations.localizationsDelegates,
        supportedLocales: OnboardingLocalizations.supportedLocales,
        home: Scaffold(
          body: OnboardingFeature.emptyNetworkWallets(
            provisioning: () => NetworkWalletProvisioning(
              settings: settings,
              inventory: inventory,
              defaults: defaults,
              secrets: secrets,
            ),
            refreshing: const Stream.empty(),
            initiallyRefreshing: false,
            onMainnet: () => fail('Unexpected Mainnet redirect'),
            onImport: () {},
            onRecoverEncryptedVault: () {},
            onReady: () => ready++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final loc = OnboardingLocalizations.of(
      tester.element(find.byType(Scaffold)),
    );
    expect(find.text(loc.walletLoadFailed), findsOneWidget);
    await tester.tap(find.text(loc.retry.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.text(loc.electrumRegtest.toUpperCase()), findsOneWidget);
    // Create, import and the regtest-only vault, then the reusable secrets.
    expect(_rowTitles(tester), [
      (loc.networkWalletCreateAction, null),
      (loc.networkWalletImportAction, null),
      (loc.onboardingEncryptedVault, null),
      (
        loc.networkWalletReuseSecret,
        '${loc.walletDetailsWalletFingerprintLabel}: ${fixture.id.hex}',
      ),
    ]);
    expect(find.text(loc.networkWalletSetupDescription), findsOneWidget);
    // Regtest supports Liquid software wallets, so there is nothing to warn.
    expect(find.byType(BullNotice), findsNothing);
    final reuse = find.text(
      '${loc.walletDetailsWalletFingerprintLabel}: ${fixture.id.hex}',
    );
    await tester.tap(reuse);
    await tester.pumpAndSettle();
    expect(find.text(loc.networkWalletBackupRequired), findsOneWidget);
    expect(ready, 0);
    await tester.tap(reuse);
    await tester.pumpAndSettle();
    expect(ready, 1);
    await tester.tap(reuse);
    await tester.pumpAndSettle();
    expect(ready, 1);
    final used = verify(
      () => defaults.execute(
        expectedNetwork: NetworkEnv.regtest,
        secret: captureAny(named: 'secret'),
      ),
    ).captured;
    expect(used.map((secret) => (secret as Secret).id), [
      fixture.id,
      fixture.id,
    ]);
  });

  testWidgets(
    'the view owns one setup session and cancels its refresh listener',
    (tester) async {
      final settings = _Settings();
      final references = _References();
      when(settings.readDeveloperEnvironment).thenAnswer(
        (_) async => Ok((
          environment: Environment.mainnet,
          isSuperuser: false,
          isDevModeEnabled: false,
        )),
      );
      final provisioning = NetworkWalletProvisioning(
        settings: settings,
        inventory: references,
        defaults: _Defaults(),
      );
      var canceled = false;
      final refreshing = StreamController<bool>(
        onCancel: () => canceled = true,
      );
      addTearDown(refreshing.close);
      var creations = 0;
      final view = OnboardingFeature.emptyNetworkWallets(
        provisioning: () {
          creations++;
          return provisioning;
        },
        refreshing: refreshing.stream,
        initiallyRefreshing: false,
        onMainnet: () {},
        onImport: () {},
        onRecoverEncryptedVault: () {},
        onReady: () {},
      );
      Widget app() => MaterialApp(home: view);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.pumpWidget(app());
      expect(creations, 1);
      verify(settings.readDeveloperEnvironment).called(1);
      verifyZeroInteractions(references);
      expect(canceled, isFalse);
      refreshing.add(false);
      refreshing.add(true);
      refreshing.add(false);
      await tester.pumpAndSettle();
      verify(settings.readDeveloperEnvironment).called(1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(canceled, isTrue);
    },
  );
  testWidgets(
    'testnet offers no vault recovery and every row waits while creating',
    (tester) async {
      final settings = _Settings();
      when(settings.readDeveloperEnvironment).thenAnswer(
        (_) async => const Ok((
          environment: Environment.testnet,
          isSuperuser: true,
          isDevModeEnabled: true,
        )),
      );
      final defaults = _Defaults();
      final pending =
          Completer<Result<List<WalletRegistration>, DefaultWalletFailure>>();
      when(() => defaults.execute(expectedNetwork: NetworkEnv.testnet))
          .thenAnswer((_) => pending.future);
      var imports = 0;
      var vaults = 0;
      var ready = 0;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          theme: AppTheme.themeData(AppThemeType.dark),
          localizationsDelegates:
              OnboardingLocalizations.localizationsDelegates,
          supportedLocales: OnboardingLocalizations.supportedLocales,
          home: Scaffold(
            body: OnboardingFeature.emptyNetworkWallets(
              provisioning: () => NetworkWalletProvisioning(
                settings: settings,
                inventory: _References(),
                defaults: defaults,
              ),
              refreshing: const Stream.empty(),
              initiallyRefreshing: false,
              onMainnet: () => fail('Unexpected Mainnet redirect'),
              onImport: () => imports++,
              onRecoverEncryptedVault: () => vaults++,
              onReady: () => ready++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final loc = OnboardingLocalizations.of(
        tester.element(find.byType(Scaffold)),
      );
      expect(find.text(loc.electrumTestnet.toUpperCase()), findsOneWidget);
      // No reusable secret without custody access, and no vault off regtest.
      expect(_rowTitles(tester), [
        (loc.networkWalletCreateAction, null),
        (loc.networkWalletImportAction, null),
      ]);
      expect(find.text(loc.networkWalletReuseSecret), findsNothing);
      expect(find.byType(BullNotice), findsNothing);
      expect(_rows(tester).every((row) => row.enabled), isTrue);

      await tester.tap(find.text(loc.networkWalletCreateAction));
      await tester.pump();
      expect(
        tester
            .widget<BullFadingLinearProgress>(
              find.byType(BullFadingLinearProgress),
            )
            .trigger,
        isTrue,
      );
      expect(_rows(tester).any((row) => row.enabled), isFalse);
      await tester.tap(find.text(loc.networkWalletImportAction));
      await tester.tap(find.text(loc.networkWalletCreateAction));
      await tester.pump();
      expect(imports, 0);
      verify(() => defaults.execute(expectedNetwork: NetworkEnv.testnet))
          .called(1);

      pending.complete(const Ok([]));
      await tester.pumpAndSettle();
      expect(ready, 1);
      expect(vaults, 0);
    },
  );

  testWidgets('the headline and the network badge are announced in their '
      'original casing', (tester) async {
    final semantics = tester.ensureSemantics();
    final settings = _Settings();
    when(settings.readDeveloperEnvironment).thenAnswer(
      (_) async => const Ok((
        environment: Environment.regtest,
        isSuperuser: true,
        isDevModeEnabled: true,
      )),
    );
    var vaults = 0;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: OnboardingLocalizations.localizationsDelegates,
        supportedLocales: OnboardingLocalizations.supportedLocales,
        home: Scaffold(
          body: OnboardingFeature.emptyNetworkWallets(
            provisioning: () => NetworkWalletProvisioning(
              settings: settings,
              inventory: _References(),
              defaults: _Defaults(),
            ),
            refreshing: const Stream.empty(),
            initiallyRefreshing: false,
            onMainnet: () => fail('Unexpected Mainnet redirect'),
            onImport: () {},
            onRecoverEncryptedVault: () => vaults++,
            onReady: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final loc = OnboardingLocalizations.of(
      tester.element(find.byType(Scaffold)),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel(loc.networkWalletSetupTitle)),
      isSemantics(label: loc.networkWalletSetupTitle, isHeader: true),
    );
    expect(find.bySemanticsLabel(loc.electrumRegtest), findsOneWidget);
    final vault = loc.onboardingEncryptedVault;
    expect(
      tester.getSemantics(find.bySemanticsLabel(vault)),
      isSemantics(label: vault, isButton: true, hasTapAction: true),
    );
    await tester.tap(find.bySemanticsLabel(vault));
    expect(vaults, 1);
    semantics.dispose();
  });

  testWidgets(
    'initial-load retry button stays pinned at the bottom with content edges',
    (tester) async {
      tester.view.physicalSize = const Size(360, 260);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final settings = _Settings();
      when(settings.readDeveloperEnvironment)
          .thenAnswer((_) async => const Err(PreferencesReadFailure()));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          theme: AppTheme.themeData(AppThemeType.dark),
          localizationsDelegates:
              OnboardingLocalizations.localizationsDelegates,
          supportedLocales: OnboardingLocalizations.supportedLocales,
          home: Scaffold(
            body: OnboardingFeature.emptyNetworkWallets(
              provisioning: () => NetworkWalletProvisioning(
                settings: settings,
                inventory: _References(),
                defaults: _Defaults(),
              ),
              refreshing: const Stream.empty(),
              initiallyRefreshing: false,
              onMainnet: () {},
              onImport: () {},
              onRecoverEncryptedVault: () {},
              onReady: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final retryButton = find.byType(BullButton);
      expect(retryButton, findsOneWidget);
      expect(
        find.ancestor(
          of: retryButton,
          matching: find.byType(SingleChildScrollView),
        ),
        findsNothing,
      );
      final buttonRect = tester.getRect(retryButton);
      expect(buttonRect.bottom, 260 - BullSpacing.md);
      expect(buttonRect.left, BullSpacing.page);
      expect(buttonRect.right, 360 - BullSpacing.page);
    },
  );
}

Iterable<BullListRow> _rows(WidgetTester tester) =>
    tester.widgetList<BullListRow>(find.byType(BullListRow));

/// Every setup choice sits in one list, in display order.
List<(String, String?)> _rowTitles(WidgetTester tester) {
  final groups = tester.widgetList<BullListGroup>(find.byType(BullListGroup));
  expect(groups, hasLength(1));
  return [
    for (final row in groups.single.children.cast<BullListRow>())
      (row.title, row.subtitle),
  ];
}
