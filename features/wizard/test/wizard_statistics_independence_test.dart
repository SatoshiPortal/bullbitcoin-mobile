import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile;
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/wizard_view.dart';

import 'test_branding.dart';
import 'wizard_test_support.dart';

Finder _switchFor(String title) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(ListTile)),
  matching: find.byType(BullSwitch),
);

Future<void> _mount(
  WidgetTester tester,
  FakeWizardRepository repository,
  List<bool> statisticsWrites, {
  bool freshInstall = false,
  bool savedStatistics = false,
  bool savedReporting = false,
}) async {
  await pumpWizard(
    tester,
    BlocProvider(
      create: (_) => buildWizardBloc(
        repository,
        FakePermissions(),
        defaultConsentToOn: freshInstall,
        initialReportingConsent: savedReporting,
        initialStatisticsConsent: savedStatistics,
        saveStatisticsConsent: (value) async {
          statisticsWrites.add(value);
          return true;
        },
      ),
      child: WizardView(
        branding: testBranding,
        exchangeAllowed: false,
        backgroundTasksAvailable: false,
      ),
    ),
  );
  await openSetup(tester);
}

void main() {
  final statistics = _switchFor('Usage statistics');
  final reports = _switchFor('Crash reports');

  for (final completion in ['CONTINUE', 'SKIP']) {
    testWidgets('$completion saves both new-install defaults as ON', (
      tester,
    ) async {
      final repository = FakeWizardRepository();
      final writes = <bool>[];
      await _mount(tester, repository, writes, freshInstall: true);

      expect(tester.widget<BullSwitch>(statistics).value, isTrue);
      expect(tester.widget<BullSwitch>(reports).value, isTrue);
      expect(writes, isEmpty);
      expect(repository.pending, isNull);
      await tester.tap(find.text(completion));
      await tester.pumpAndSettle();
      expect(writes, [true]);
      expect(repository.pending?.reportingConsent, isTrue);
      expect(
        repository.pending?.touched,
        contains(WizardField.reportingConsent),
      );
    });
  }

  for (final off in ['Usage statistics', 'Crash reports', 'both']) {
    testWidgets('Skip preserves explicit OFF for $off', (tester) async {
      final repository = FakeWizardRepository();
      final writes = <bool>[];
      await _mount(tester, repository, writes, freshInstall: true);
      final statisticsOn = off == 'Crash reports';
      final reportsOn = off == 'Usage statistics';
      for (final toggle in [
        if (!statisticsOn) statistics,
        if (!reportsOn) reports,
      ]) {
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<BullSwitch>(statistics).value, statisticsOn);
      expect(tester.widget<BullSwitch>(reports).value, reportsOn);
      expect(writes, isEmpty);
      await tester.tap(find.text('SKIP'));
      await tester.pumpAndSettle();
      expect(writes, [statisticsOn]);
      expect(repository.pending?.reportingConsent, reportsOn);
    });
  }

  testWidgets('existing consent is shown but not rewritten on Skip', (
    tester,
  ) async {
    final repository = FakeWizardRepository();
    final writes = <bool>[];
    await _mount(tester, repository, writes, savedStatistics: true);
    expect(tester.widget<BullSwitch>(statistics).value, isTrue);
    expect(tester.widget<BullSwitch>(reports).value, isFalse);
    await tester.tap(find.text('SKIP'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(repository.pending?.touched, isEmpty);
  });
}
