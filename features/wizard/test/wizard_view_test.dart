import 'dart:async';

import 'package:bull_pricer/bull_pricer.dart' show SupportedCurrency;
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullListGroup,
        BullListRow,
        BullPickerSheet,
        BullSizes,
        BullSpacing,
        BullSwitch;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart' show Environment, Language;
import 'package:settings/settings.dart'
    show SettingsLocalizations, TranslationWarningBottomSheet;
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/widgets/setup_step.dart';
import 'package:wizard/src/widgets/wizard_server_sheet.dart';
import 'package:wizard/src/wizard_view.dart';

import 'test_branding.dart';
import 'wizard_test_support.dart';

Future<void> _pumpView(
  WidgetTester tester,
  FakeWizardRepository repository, {
  FakePermissions? permissions,
  bool exchangeAllowed = false,
  bool backgroundTasksAvailable = false,
  bool allowDeveloperNetwork = false,
}) => pumpWizard(
  tester,
  BlocProvider(
    create: (_) =>
        buildWizardBloc(repository, permissions ?? FakePermissions()),
    child: WizardView(
      branding: testBranding,
      exchangeAllowed: exchangeAllowed,
      backgroundTasksAvailable: backgroundTasksAvailable,
      allowDeveloperNetwork: allowDeveloperNetwork,
    ),
  ),
);

Finder _setupRow(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(BullListRow));

Future<void> _openServerSheet(WidgetTester tester, Finder row) async {
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(find.byType(WizardServerSheet), findsOneWidget);
}

final _networkPrivacySwitch = find.descendant(
  of: _setupRow('Network privacy'),
  matching: find.byType(BullSwitch),
);

Future<void> _showNetworkPrivacy(WidgetTester tester) async {
  await openSetup(tester);
  await tester.tap(_networkPrivacySwitch);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the welcome button has its own tappable bounds', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpView(tester, FakeWizardRepository());

    final button = find.semantics.byLabel('Get started');
    final visibleButton = find.byType(BullButton).hitTestable();
    expect(button, findsOne);
    final node = button.evaluate().single;
    expect(
      node,
      isSemantics(label: 'Get started', isButton: true, hasTapAction: true),
    );
    var bounds = node.rect;
    for (var ancestor = node; ;) {
      if (ancestor.transform case final transform?) {
        bounds = MatrixUtils.transformRect(transform, bounds);
      }
      final parent = ancestor.parent;
      if (parent == null) break;
      ancestor = parent;
    }
    expect(bounds, tester.getRect(visibleButton));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Own your Money')),
      isSemantics(label: 'Own your Money', isHeader: true, hasTapAction: false),
    );

    await tester.tapAt(bounds.center);
    await tester.pumpAndSettle();
    expect(find.byType(SetupStep), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the wizard is the welcome page then the setup page', (
    tester,
  ) async {
    await _pumpView(tester, FakeWizardRepository());
    final pages =
        tester.widget<PageView>(find.byType(PageView)).childrenDelegate
            as SliverChildListDelegate;
    expect(pages.children, hasLength(2));
    final welcomeTitle = find.semantics.byPredicate(
      (node) => node.label.split('\n').contains('Own your Money'),
    );
    final setupTitle = find.bySemanticsLabel('Before you start');
    expect(welcomeTitle, findsOne);
    expect(find.text('ENGLISH'), findsNothing);
    expect(find.text('USD'), findsNothing);
    expect(find.text('GET STARTED'), findsOneWidget);

    await openSetup(tester);
    expect(find.byType(SetupStep), findsOneWidget);
    expect(setupTitle, findsOneWidget);
    final order = [
      'The app works best with these. Change them any time in Settings.',
      'HELP IMPROVE BULL',
      'Usage statistics',
      'Crash reports',
      'PRIVACY',
      'Network privacy',
      'CONTINUE',
      'ENGLISH',
    ];
    var previousTop = tester.getTopLeft(setupTitle).dy;
    for (final label in order) {
      final top = tester.getTopLeft(find.text(label)).dy;
      expect(top, greaterThan(previousTop), reason: label);
      previousTop = top;
    }
    // Background tasks stay on by default and notifications are asked on
    // Continue: neither has a row.
    expect(find.text('Background Tasks'), findsNothing);
    expect(find.text('Notifications'), findsNothing);
    expect(find.text('Dark Mode'), findsNothing);
    expect(find.text('USD'), findsOneWidget);

    final back = MaterialLocalizations.of(
      tester.element(find.byType(SetupStep)),
    ).backButtonTooltip;
    await tester.tap(find.byTooltip(back));
    await tester.pumpAndSettle();
    expect(welcomeTitle, findsOne);
    expect(setupTitle, findsNothing);
    expect(find.text('GET STARTED'), findsOneWidget);
  });

  testWidgets('wizard stages the confirmed network before completion', (
    tester,
  ) async {
    final repository = FakeWizardRepository();
    await _pumpView(tester, repository, allowDeveloperNetwork: true);
    await unlockSuperuser(tester);
    await openSetup(tester);
    final mainnet = find.text('Mainnet');
    await tester.ensureVisible(mainnet);
    await tester.pumpAndSettle();
    await tester.tap(mainnet);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Testnet').last);
    await tester.pumpAndSettle();
    final loc = SettingsLocalizations.of(tester.element(find.text('Network')));
    await tester.tap(find.text(loc.settingsDevModeUnderstandButton));
    await tester.pumpAndSettle();
    expect(find.text('Testnet'), findsOneWidget);
    // The rows stay when the user goes back and comes again.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await openSetup(tester);
    expect(find.text('Testnet'), findsOneWidget);
    await tester.tap(find.text('SKIP'));
    await tester.pump();
    expect(repository.pending?.screenPrivacy, isFalse);
    expect(repository.pending?.touched, contains(WizardField.screenPrivacy));
    expect(repository.pending?.network, Environment.testnet);
    expect(repository.pending?.touched, contains(WizardField.network));
    await tester.pump(const Duration(seconds: 4));
  });

  for (final allowed in [false, true]) {
    testWidgets(
      'the exchange default follows the platform permission $allowed',
      (tester) async {
        final repository = FakeWizardRepository();
        await _pumpView(tester, repository, exchangeAllowed: allowed);
        await openSetup(tester);
        expect(find.text('BULL Exchange'), findsNothing);

        // Skip preserves the fresh-install defaults.
        await tester.tap(find.text('SKIP'));
        await tester.pump();

        final saved = repository.pending;
        expect(saved, isNotNull);
        expect(saved?.reportingConsent, isFalse);
        expect(saved?.touched, isNot(contains(WizardField.backgroundTasks)));
        // Where the platform allows the exchange, finishing stages its
        // default (on) with no choice offered.
        expect(saved?.touched.contains(WizardField.exchangeAccess), allowed);
        expect(saved?.exchangeAccess, isTrue);
      },
    );
  }

  testWidgets('Continue asks for notifications once and saves after refusal', (
    tester,
  ) async {
    final permissions = FakePermissions();
    final repository = DelayedWizardRepository();
    await _pumpView(
      tester,
      repository,
      permissions: permissions,
      backgroundTasksAvailable: true,
    );
    await openSetup(tester);
    await tester.tap(find.text('CONTINUE'));
    await tester.pump();
    expect(permissions.requests, 1);
    // A refusal still completes the wizard.
    repository.write.complete();
    await tester.pumpAndSettle();
    expect(repository.attempts, 1);
    expect(repository.pending, isNotNull);
    expect(
      repository.pending?.touched,
      isNot(contains(WizardField.backgroundTasks)),
    );
  });

  testWidgets('Skip completes without asking for notifications', (
    tester,
  ) async {
    final permissions = FakePermissions();
    final repository = FakeWizardRepository();
    await _pumpView(
      tester,
      repository,
      permissions: permissions,
      backgroundTasksAvailable: true,
    );
    await openSetup(tester);
    await tester.tap(find.text('SKIP'));
    await tester.pumpAndSettle();
    expect(permissions.requests, 0);
    expect(repository.pending, isNotNull);
  });

  for (final (label, available, allowed) in [
    ('no background tasks on this platform', false, false),
    ('notifications already allowed', true, true),
  ]) {
    testWidgets('Continue does not ask when $label', (tester) async {
      final permissions = FakePermissions()..allowed = allowed;
      final repository = FakeWizardRepository();
      await _pumpView(
        tester,
        repository,
        permissions: permissions,
        backgroundTasksAvailable: available,
      );
      await openSetup(tester);
      await tester.tap(find.text('CONTINUE'));
      await tester.pumpAndSettle();
      expect(permissions.requests, 0);
      expect(repository.pending, isNotNull);
    });
  }

  testWidgets('language and currency are picked from sheets and staged', (
    tester,
  ) async {
    final repository = FakeWizardRepository();
    await _pumpView(tester, repository);
    await openSetup(tester);

    final currency = find.bySemanticsLabel('Default currency: USD');
    expect(currency, findsOneWidget);
    expect(tester.getSize(currency).height, BullSizes.touchTarget);
    final continueButton = find.widgetWithText(BullButton, 'CONTINUE');
    expect(
      tester.getBottomLeft(currency).dy -
          tester.getBottomLeft(continueButton).dy,
      BullSpacing.xs + BullSizes.compactTouchTarget,
    );
    await tester.tap(find.text('USD'));
    await tester.pumpAndSettle();
    expect(find.byType(BullPickerSheet<SupportedCurrency>), findsOneWidget);
    await tester.tap(find.textContaining('CAD'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('CAD'), findsOneWidget);
    expect(find.bySemanticsLabel('Default currency: CAD'), findsOneWidget);

    final french = Language.values.firstWhere((l) => l.languageCode == 'fr');
    final language = find.bySemanticsLabel('Language: English');
    expect(language, findsOneWidget);
    expect(tester.getSize(language).height, BullSizes.touchTarget);
    await tester.tap(find.text('ENGLISH'));
    await tester.pumpAndSettle();
    expect(find.byType(BullPickerSheet<Language>), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(french.label),
      200,
      scrollable: find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text(french.label));
    await tester.pumpAndSettle();
    expect(find.byType(BullPickerSheet<Language>), findsNothing);
    // A machine-translated language shows the translation warning.
    expect(find.byType(TranslationWarningBottomSheet), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text(french.label.toUpperCase()), findsOneWidget);

    expect(repository.pending, isNull);
    await tester.tap(find.text('SKIP'));
    await tester.pump();
    expect(repository.pending?.defaultCurrency, 'CAD');
    expect(repository.pending?.language, french);
    expect(
      repository.pending?.touched,
      containsAll([WizardField.language, WizardField.defaultCurrency]),
    );
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Why we ask opens the mission sheet', (tester) async {
    await _pumpView(tester, FakeWizardRepository());
    await openSetup(tester);
    await tester.tap(find.bySemanticsLabel('Why we ask'));
    await tester.pumpAndSettle();
    expect(find.text('Help the Bull mission'), findsOneWidget);
    await tester.ensureVisible(find.text('GOT IT'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Help the Bull mission'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('the network privacy switch reveals the server rows', (
    tester,
  ) async {
    await _pumpView(tester, FakeWizardRepository());
    await openSetup(tester);
    final privacy = _networkPrivacySwitch;
    const electrum = 'Custom Electrum server';
    const mempool = 'Custom Mempool server';
    const rows = [electrum, mempool];
    expect(
      tester.getSemantics(privacy),
      matchesSemantics(
        label: 'Network privacy\nYour own servers',
        hasToggledState: true,
        hasTapAction: true,
        hasFocusAction: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
      ),
    );
    for (final title in rows) {
      expect(find.text(title), findsNothing);
    }
    await tester.tap(privacy);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(privacy),
      matchesSemantics(
        label: 'Network privacy\nYour own servers',
        hasToggledState: true,
        isToggled: true,
        hasTapAction: true,
        hasFocusAction: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
      ),
    );
    for (final title in rows) {
      expect(find.text(title), findsOneWidget);
    }
    Finder subtitle(String title, String value) =>
        find.descendant(of: _setupRow(title), matching: find.text(value));

    const defaultServer = 'Bull Bitcoin (default)';
    expect(subtitle(electrum, defaultServer), findsOneWidget);
    expect(subtitle(mempool, defaultServer), findsOneWidget);
    for (final (title, address) in [
      (electrum, 'electrum.example:50002'),
      (mempool, 'mempool.example'),
    ]) {
      await _openServerSheet(tester, _setupRow(title));
      await tester.enterText(find.byType(TextField), address);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('SAVE'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Save'));
      await tester.pumpAndSettle();
      expect(subtitle(title, address), findsOneWidget);
      expect(subtitle(title, defaultServer), findsNothing);
      if (title == electrum) {
        expect(subtitle(mempool, defaultServer), findsOneWidget);
      }
    }
    expect(subtitle(electrum, 'electrum.example:50002'), findsOneWidget);
    await tester.ensureVisible(privacy);
    await tester.pumpAndSettle();
    await tester.tap(privacy);
    await tester.pumpAndSettle();
    for (final title in rows) {
      expect(find.text(title), findsNothing);
    }
  });

  testWidgets('network privacy only reveals custom server rows', (
    tester,
  ) async {
    final repository = FakeWizardRepository();
    await _pumpView(tester, repository);
    await _showNetworkPrivacy(tester);

    expect(_setupRow('Custom Electrum server'), findsOneWidget);
    expect(_setupRow('Custom Mempool server'), findsOneWidget);
    expect(_setupRow('Tor'), findsNothing);
    expect(find.text('Your own servers'), findsOneWidget);
    final group = find.ancestor(
      of: _networkPrivacySwitch,
      matching: find.byType(BullListGroup),
    );
    expect(
      find.descendant(of: group, matching: find.byType(BullListRow)),
      findsNWidgets(3),
    );

    await tester.tap(find.text('SKIP'));
    await tester.pumpAndSettle();
    expect(repository.pending?.touched, isEmpty);
  });

  testWidgets('only the Electrum sheet moves during the keyboard animation', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 840);
    addTearDown(tester.view.reset);
    await _pumpView(tester, FakeWizardRepository());
    await _showNetworkPrivacy(tester);
    await _openServerSheet(tester, _setupRow('Custom Electrum server'));
    await tester.showKeyboard(find.byType(TextField));
    await tester.pumpAndSettle();

    final pageFooter = find.text('CONTINUE');
    final sheetFooter = find.text('SAVE');
    final pageBounds = tester.getRect(pageFooter);
    final sheetBottom = tester.getBottomLeft(sheetFooter).dy;
    for (final inset in [60.0, 140.0, 260.0, 140.0, 60.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump();
      expect(tester.getRect(pageFooter), pageBounds);
      expect(tester.getBottomLeft(sheetFooter).dy, sheetBottom - inset);
    }
    expect(tester.testTextInput.isVisible, isTrue);
  });

  for (final (field, input, address, ssl) in [
    (
      WizardField.electrumServer,
      'electrum.example:50002:s',
      'electrum.example:50002',
      true,
    ),
    (
      WizardField.electrumServer,
      '  electrum.example:50001:t  ',
      'electrum.example:50001',
      false,
    ),
    (
      WizardField.electrumServer,
      'electrum.example.onion:50001',
      'electrum.example.onion:50001',
      false,
    ),
    (
      WizardField.mempoolServer,
      '  https://MEMPOOL.example/  ',
      'mempool.example',
      true,
    ),
    (
      WizardField.mempoolServer,
      'http://mempool.example',
      'mempool.example',
      false,
    ),
    (WizardField.mempoolServer, 'mempool.example', 'mempool.example', true),
  ]) {
    final electrum = field == WizardField.electrumServer;
    final title = electrum ? 'Custom Electrum server' : 'Custom Mempool server';
    final malformed = electrum
        ? 'https://electrum.example:50001'
        : 'https://mempool.example/api';
    testWidgets('$title validates and stages ${input.trim()} (TLS: $ssl)', (
      tester,
    ) async {
      final repository = FakeWizardRepository();
      await _pumpView(tester, repository);
      await _showNetworkPrivacy(tester);
      final row = _setupRow(title);
      final sheet = find.byType(WizardServerSheet);
      final inputField = find.descendant(
        of: sheet,
        matching: find.byType(TextField),
      );
      final save = find.bySemanticsLabel('Save');
      SemanticsFinder named(String label) => find.semantics.byPredicate(
        (node) => node.label.split('\n').contains(label),
      );
      Future<void> expectSaveEnabled(bool enabled) async {
        await tester.ensureVisible(find.text('SAVE'));
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(save),
          isSemantics(
            isButton: true,
            hasEnabledState: true,
            isEnabled: enabled,
            hasTapAction: enabled,
          ),
        );
      }

      const requiredAddress = 'Enter a server address.';
      const invalidAddress = 'That address does not look right.';
      const notice =
          'Bull tests the connection once setup finishes. If it fails, the address stays saved until you change it.';
      await _openServerSheet(tester, row);
      expect(named(title), findsOne);
      expect(named('Address'), findsOne);
      expect(named(notice), findsOne);
      expect(named(requiredAddress), findsNothing);
      expect(named(invalidAddress), findsNothing);
      await expectSaveEnabled(false);

      await tester.enterText(inputField, malformed);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(inputField).controller?.text, malformed);
      expect(named(requiredAddress), findsNothing);
      expect(named(invalidAddress), findsOne);
      await expectSaveEnabled(false);

      await tester.enterText(inputField, '');
      await tester.pumpAndSettle();
      expect(named(invalidAddress), findsNothing);
      expect(named(requiredAddress), findsOne);
      await expectSaveEnabled(false);

      await tester.enterText(inputField, input);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(inputField).controller?.text, input);
      expect(named(invalidAddress), findsNothing);
      expect(named(requiredAddress), findsNothing);
      await expectSaveEnabled(true);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(tester.widget<BullListRow>(row).subtitle, address);
      expect(repository.pending, isNull);

      await _openServerSheet(tester, row);
      expect(tester.widget<TextField>(inputField).controller?.text, address);
      expect(named(requiredAddress), findsNothing);
      expect(named(invalidAddress), findsNothing);
      await expectSaveEnabled(true);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);

      await tester.tap(find.text('SKIP'));
      await tester.pumpAndSettle();
      final pending = repository.pending;
      final server = electrum
          ? pending?.electrumServer
          : pending?.mempoolServer;
      expect(pending?.touched, {field});
      expect(server?.url, address);
      expect(server?.enableSsl, ssl);
    });
  }

  for (final (title, field, input, address) in [
    (
      'Custom Electrum server',
      WizardField.electrumServer,
      'electrum.example:50001:t',
      'electrum.example:50001',
    ),
    (
      'Custom Mempool server',
      WizardField.mempoolServer,
      'http://mempool.example',
      'mempool.example',
    ),
  ]) {
    testWidgets('$title keeps TLS off when saved again without editing', (
      tester,
    ) async {
      final repository = FakeWizardRepository();
      await _pumpView(tester, repository);
      await _showNetworkPrivacy(tester);
      final row = _setupRow(title);
      final sheet = find.byType(WizardServerSheet);
      final textField = find.descendant(
        of: sheet,
        matching: find.byType(TextField),
      );
      final subtitle = find.descendant(of: row, matching: find.text(address));

      Future<void> save() async {
        await tester.ensureVisible(find.text('SAVE'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Save'));
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(subtitle, findsOneWidget);
        expect(tester.widget<BullListRow>(row).subtitle, address);
      }

      await _openServerSheet(tester, row);
      await tester.enterText(textField, input);
      await tester.pumpAndSettle();
      await save();

      await _openServerSheet(tester, row);
      expect(tester.widget<TextField>(textField).controller?.text, address);
      await save();

      await tester.tap(find.text('SKIP'));
      await tester.pumpAndSettle();
      final pending = repository.pending;
      final server = field == WizardField.electrumServer
          ? pending?.electrumServer
          : pending?.mempoolServer;
      expect(pending?.touched, {field});
      expect(server?.url, address);
      expect(server?.enableSsl, isFalse);
    });
  }

  testWidgets('Continue saves once and lets the user retry a failed write', (
    tester,
  ) async {
    final repository = DelayedWizardRepository();
    await _pumpView(tester, repository);
    await openSetup(tester);
    await tester.tap(find.text('CONTINUE'));
    await tester.tap(find.text('CONTINUE'), warnIfMissed: false);
    await tester.pump();
    expect(repository.attempts, 1);
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    repository.write.completeError(Exception('write failed'));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t save your preferences.'), findsOneWidget);
    expect(find.text('RETRY'), findsOneWidget);
    repository.write = Completer<void>();
    await tester.tap(find.text('RETRY'));
    await tester.pump();
    repository.write.complete();
    await tester.pump();
    await tester.pump();
    expect(repository.attempts, 2);
    expect(find.byType(PageView), findsOneWidget);
    expect(find.text('Starting your wallet…'), findsNothing);
  });
}

class DelayedWizardRepository extends FakeWizardRepository {
  var write = Completer<void>();
  int attempts = 0;
  @override
  Future<void> savePending(WizardChoices choices) async {
    attempts++;
    await write.future;
    await super.savePending(choices);
  }
}
