import 'dart:ui' show SemanticsAction, Tristate;

import 'package:bull_ui/bull_ui.dart'
    show
        BullBrandAssets,
        BullButton,
        BullConfirmDialog,
        BullPickerChip,
        BullSevenTapAction,
        BullSwitch;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show RegtestProfile;
import 'package:settings_pages/settings_pages.dart' show SettingsLocalizations;
import 'package:wizard/generated/l10n/wizard_localizations.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/widgets/setup_step.dart';
import 'package:wizard/src/wizard_view.dart';
import 'package:wizard/src/widgets/wizard_network_control.dart';

import 'test_branding.dart';
import 'wizard_test_support.dart';

final _dataBackupSwitch = find.descendant(
  of: find.ancestor(
    of: find.text('Metadata backup'),
    matching: find.byType(ListTile),
  ),
  matching: find.byType(BullSwitch),
);

final _privacySwitch = find.descendant(
  of: find.ancestor(
    of: find.text('Screen Privacy'),
    matching: find.byType(ListTile),
  ),
  matching: find.byType(BullSwitch),
);

SemanticsFinder _semanticsId(String id) =>
    find.semantics.byPredicate((node) => node.identifier == id);

Future<FakeWizardRepository> _pump(
  WidgetTester tester, {
  bool allowDeveloperNetwork = true,
  bool backgroundTasksAvailable = false,
}) async {
  final repository = FakeWizardRepository();
  await pumpWizard(
    tester,
    BlocProvider(
      create: (_) => buildWizardBloc(repository, FakePermissions()),
      child: WizardView(
        branding: testBranding,
        exchangeAllowed: false,
        backgroundTasksAvailable: backgroundTasksAvailable,
        allowDeveloperNetwork: allowDeveloperNetwork,
      ),
    ),
  );
  return repository;
}

Future<void> _revealSuperuserRows(WidgetTester tester) async {
  final network = find.byType(BullPickerChip<Environment>);
  await tester.ensureVisible(network);
  await tester.pumpAndSettle();
}

/// Where the staged choices end up once the wizard is completed.
Future<WizardChoices?> _finish(
  WidgetTester tester,
  FakeWizardRepository repository,
) async {
  await tester.tap(find.text('SKIP'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 4));
  return repository.pending;
}

void main() {
  testWidgets('the logo keeps its aspect ratio inside a 48 dp tap target', (
    tester,
  ) async {
    const logo = BullBrandAssets.lightLogo;
    await pumpWizard(
      tester,
      Scaffold(
        body: WizardNetworkControl(
          logo: logo,
          unlocked: false,
          onToggled: () {},
        ),
      ),
    );
    final image = find.byType(Image);
    await tester.runAsync(() => precacheImage(logo, tester.element(image)));
    await tester.pump();

    final target = find.descendant(
      of: find.byType(BullSevenTapAction),
      matching: find.byType(GestureDetector),
    );
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      expect(_semanticsId('wizard.superuser.unlock'), findsOne);
    } finally {
      semantics.dispose();
    }
    final targetRect = tester.getRect(target);
    expect(targetRect.width, greaterThanOrEqualTo(48));
    expect(targetRect.height, greaterThanOrEqualTo(48));
    final imageRect = tester.getRect(image);
    expect(imageRect.size, const Size(48, 27));
    expect(imageRect.topLeft, targetRect.topLeft);
  });

  testWidgets('seven logo taps confirm unlock and reveal the settings', (
    tester,
  ) async {
    await _pump(tester, backgroundTasksAvailable: true);
    await unlockSuperuser(tester, dismissNotice: false);
    final context = tester.element(find.byType(WizardView));
    final message = SettingsLocalizations.of(context)
        .settingsSuperuserModeUnlockedMessage;
    expect(find.text(message), findsOneWidget);
    await openSetup(tester);
    expect(find.text('SUPERUSER'), findsOneWidget);
    expect(find.text('Screen Privacy'), findsOneWidget);
    expect(find.text('Network'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('the rows are hidden until seven taps unlock them', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    expect(find.text('SUPERUSER'), findsNothing);
    await openSetup(tester);
    expect(find.text('SUPERUSER'), findsNothing);
    expect(find.text('Screen Privacy'), findsNothing);
    expect(find.text('Network'), findsNothing);
    expect(_semanticsId('wizard.screen_privacy'), findsNothing);
    expect(_semanticsId('wizard.network.selector'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await unlockSuperuser(tester);
    // No separate page or link: the rows are on the settings step.
    expect(find.text('SUPERUSER'), findsNothing);
    await openSetup(tester);
    await _revealSuperuserRows(tester);
    expect(find.bySemanticsLabel('Superuser'), findsOneWidget);
    expect(find.text('Screen Privacy'), findsOneWidget);
    expect(find.text('Network'), findsOneWidget);
    expect(_semanticsId('wizard.screen_privacy'), findsOne);
    expect(_semanticsId('wizard.network.selector'), findsOne);
    semantics.dispose();
  });

  testWidgets('the screen privacy switch is on and stages its change', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final repository = await _pump(tester);
    await unlockSuperuser(tester);
    await openSetup(tester);
    await _revealSuperuserRows(tester);
    final privacy = _semanticsId('wizard.screen_privacy');
    expect(privacy, findsOne);
    // The row is one merged node: the title and the switch state together.
    final row = tester.getSemantics(_privacySwitch).getSemanticsData();
    expect(row.identifier, 'wizard.screen_privacy');
    expect(row.label, 'Screen Privacy');
    expect(row.hasAction(SemanticsAction.tap), isTrue);
    expect(row.flagsCollection.isToggled, Tristate.isTrue);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(_privacySwitch);
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(_privacySwitch)
          .getSemanticsData()
          .flagsCollection
          .isToggled,
      Tristate.isFalse,
    );

    final staged = await _finish(tester, repository);
    expect(staged?.screenPrivacy, isFalse);
    expect(staged?.touched, contains(WizardField.screenPrivacy));
    semantics.dispose();
  });

  testWidgets('a network pick needs the consent and stays after it', (
    tester,
  ) async {
    final repository = await _pump(tester);
    await unlockSuperuser(tester);
    await openSetup(tester);
    await _revealSuperuserRows(tester);
    final chip = find.byType(BullPickerChip<Environment>);
    expect(chip, findsOneWidget);

    await tester.tap(find.text('Mainnet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Testnet'));
    await tester.pumpAndSettle();
    final loc = SettingsLocalizations.of(tester.element(chip));
    expect(find.text(loc.settingsDevModeWarningTitle), findsOneWidget);
    // Cancelling keeps mainnet.
    await tester.tap(
      find.text(
        MaterialLocalizations.of(tester.element(chip)).cancelButtonLabel
            .toUpperCase(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mainnet'), findsOneWidget);
    expect(find.text('Testnet'), findsNothing);

    await tester.tap(find.text('Mainnet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Testnet'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(loc.settingsDevModeUnderstandButton.toUpperCase()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Testnet'), findsOneWidget);

    expect(tester.widget<BullSwitch>(_privacySwitch).value, isFalse);
    await tester.tap(_privacySwitch);
    await tester.pumpAndSettle();
    // A manual override survives a round trip through mainnet.
    await tester.tap(find.text('Testnet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mainnet'));
    await tester.pumpAndSettle();
    expect(find.text(loc.settingsDevModeWarningTitle), findsNothing);
    await tester.tap(find.text('Mainnet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Testnet'));
    await tester.pumpAndSettle();
    expect(find.text(loc.settingsDevModeWarningTitle), findsNothing);

    final staged = await _finish(tester, repository);
    expect(staged?.screenPrivacy, isTrue);
    expect(staged?.network, Environment.testnet);
    expect(staged?.touched, contains(WizardField.network));
  });

  for (final configured in [false, true]) {
    testWidgets('the regtest item follows the supplied profile ($configured)', (
      tester,
    ) async {
      await pumpWizard(
        tester,
        Scaffold(
          body: WizardSuperuserOptions(
            title: 'Superuser',
            screenPrivacy: true,
            network: Environment.mainnet,
            onScreenPrivacyPicked: (_) {},
            onNetworkPicked: (_) {},
            allowDeveloperNetwork: true,
            dataBackup: false,
            onDataBackupPicked: (_) {},
            dataBackupTitle: 'Metadata backup',
            dataBackupDetail: 'Detail',
            regtestProfileResolver: () => configured
                ? RegtestProfile.forRegtest(host: 'stack', defines: const {})
                : null,
          ),
        ),
      );
      await tester.tap(find.text('Mainnet'));
      await tester.pumpAndSettle();
      expect(find.text('Testnet'), findsOneWidget);
      expect(find.text('Regtest'), configured ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('the network row is hidden where developer networks are off', (
    tester,
  ) async {
    await _pump(tester, allowDeveloperNetwork: false);
    await unlockSuperuser(tester);
    await openSetup(tester);
    expect(find.text('Screen Privacy'), findsOneWidget);
    expect(find.text('Network'), findsNothing);
    expect(find.byType(BullPickerChip<Environment>), findsNothing);
  });

  testWidgets('seven more taps lock again and reset the choices', (
    tester,
  ) async {
    final repository = await _pump(tester);
    await unlockSuperuser(tester);
    await openSetup(tester);
    await _revealSuperuserRows(tester);
    await tester.tap(_privacySwitch);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mainnet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Testnet'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(
        SettingsLocalizations.of(tester.element(find.text('Network')))
            .settingsDevModeUnderstandButton
            .toUpperCase(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await unlockSuperuser(tester);
    await openSetup(tester);
    expect(find.text('Screen Privacy'), findsNothing);
    expect(find.text('Network'), findsNothing);

    final staged = await _finish(tester, repository);
    expect(staged?.network, isNull);
    expect(staged?.touched, isNot(contains(WizardField.network)));
    expect(staged?.screenPrivacy, isTrue);
    expect(staged?.touched, isNot(contains(WizardField.screenPrivacy)));
  });

  group('the Data backup option', () {
    Future<FakeWizardRepository> developerNetwork(WidgetTester tester) async {
      final repository = await _pump(tester);
      await unlockSuperuser(tester);
      await openSetup(tester);
      await _revealSuperuserRows(tester);
      return repository;
    }

    Future<void> chooseTestnet(WidgetTester tester) async {
      await tester.tap(find.text('Mainnet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Testnet'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text(
          SettingsLocalizations.of(tester.element(find.text('Network')))
              .settingsDevModeUnderstandButton
              .toUpperCase(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder dataBackup() => find.bySemanticsLabel('Metadata backup');

    testWidgets('is absent without superuser, then on mainnet', (tester) async {
      await _pump(tester);
      await openSetup(tester);
      expect(find.text('Metadata backup'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await unlockSuperuser(tester);
      await openSetup(tester);
      await _revealSuperuserRows(tester);
      expect(find.text('Network'), findsOneWidget);
      expect(find.text('Metadata backup'), findsNothing);
    });

    testWidgets(
      're-entering the step with testnet chosen opens it at the top',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await developerNetwork(tester);
        await chooseTestnet(tester);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await openSetup(tester);

        final pages = tester.widget<PageView>(find.byType(PageView));
        expect(pages.controller?.page, 1);
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SetupStep),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(scrollable.position.pixels, 0);
        final top = tester.getTopLeft(find.text('Usage statistics')).dy;
        expect(top, lessThan(300));
      },
    );

    testWidgets('shows its whole French detail on a small screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fr = await WizardLocalizations.delegate.load(const Locale('fr'));
      await pumpWizard(
        tester,
        Scaffold(
          body: WizardSuperuserOptions(
            title: 'Superuser',
            screenPrivacy: true,
            network: Environment.testnet,
            onScreenPrivacyPicked: (_) {},
            onNetworkPicked: (_) {},
            allowDeveloperNetwork: true,
            dataBackup: false,
            onDataBackupPicked: (_) {},
            dataBackupTitle: fr.wizardDataBackupTitle,
            dataBackupDetail: fr.wizardDataBackupDetail,
          ),
        ),
      );
      final detail = tester.renderObject<RenderParagraph>(
        find.text(fr.wizardDataBackupDetail),
      );
      expect(detail.didExceedMaxLines, isFalse);
    });

    testWidgets('scrolls into view above the pinned continue button', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await developerNetwork(tester);
      await chooseTestnet(tester);

      final tile = find.ancestor(
        of: find.text('Metadata backup'),
        matching: find.byType(ListTile),
      );
      final footer = find.widgetWithText(BullButton, 'CONTINUE');
      expect(
        tester.getBottomLeft(tile).dy,
        lessThanOrEqualTo(tester.getTopLeft(footer).dy),
      );
    });

    testWidgets('appears with a developer network, named and with its state', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await developerNetwork(tester);
      await chooseTestnet(tester);

      expect(find.text('Metadata backup'), findsOneWidget);
      expect(dataBackup(), findsWidgets);
      expect(
        tester.getSemantics(dataBackup().last).flagsCollection.isToggled,
        Tristate.isFalse,
      );
      await tester.ensureVisible(_dataBackupSwitch);
      await tester.pumpAndSettle();
      await tester.tap(_dataBackupSwitch);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(dataBackup().last).flagsCollection.isToggled,
        Tristate.isTrue,
      );
      semantics.dispose();
    });

    testWidgets('is staged for the module that owns it', (tester) async {
      final repository = await developerNetwork(tester);
      await chooseTestnet(tester);
      await tester.ensureVisible(_dataBackupSwitch);
      await tester.pumpAndSettle();
      await tester.tap(_dataBackupSwitch);
      await tester.pumpAndSettle();

      final staged = await _finish(tester, repository);
      expect(staged?.dataBackup, isTrue);
      expect(staged?.touched, contains(WizardField.dataBackup));
      expect(staged?.network, Environment.testnet);
    });

    testWidgets('is dropped when the network goes back to mainnet', (
      tester,
    ) async {
      final repository = await developerNetwork(tester);
      await chooseTestnet(tester);
      await tester.ensureVisible(_dataBackupSwitch);
      await tester.pumpAndSettle();
      await tester.tap(_dataBackupSwitch);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Testnet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mainnet'));
      await tester.pumpAndSettle();
      expect(find.text('Metadata backup'), findsNothing);

      final staged = await _finish(tester, repository);
      expect(
        staged?.touched ?? const <WizardField>{},
        isNot(contains(WizardField.dataBackup)),
      );
    });
  });

  group('confirmDeveloperNetwork', () {
    testWidgets('uses BullConfirmDialog and returns true on confirm', (
      tester,
    ) async {
      late BuildContext hostContext;
      await pumpWizard(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) {
              hostContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final resultFuture = confirmDeveloperNetwork(hostContext);
      await tester.pumpAndSettle();

      expect(find.byType(BullConfirmDialog), findsOneWidget);
      expect(
        tester
            .widget<BullConfirmDialog>(find.byType(BullConfirmDialog))
            .neutral,
        isTrue,
      );
      expect(find.byType(AlertDialog), findsNothing);

      final loc = SettingsLocalizations.of(hostContext);
      await tester.tap(
        find.text(loc.settingsDevModeUnderstandButton.toUpperCase()),
      );
      await tester.pumpAndSettle();

      expect(await resultFuture, isTrue);
    });

    testWidgets('uses BullConfirmDialog and returns false on cancel', (
      tester,
    ) async {
      late BuildContext hostContext;
      await pumpWizard(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) {
              hostContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final resultFuture = confirmDeveloperNetwork(hostContext);
      await tester.pumpAndSettle();

      expect(find.byType(BullConfirmDialog), findsOneWidget);
      expect(
        tester
            .widget<BullConfirmDialog>(find.byType(BullConfirmDialog))
            .neutral,
        isTrue,
      );
      expect(find.byType(AlertDialog), findsNothing);

      final cancelLabel = MaterialLocalizations.of(hostContext)
          .cancelButtonLabel
          .toUpperCase();
      await tester.tap(find.text(cancelLabel));
      await tester.pumpAndSettle();

      expect(await resultFuture, isFalse);
    });
  });
}
