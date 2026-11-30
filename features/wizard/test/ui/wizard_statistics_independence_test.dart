import 'package:material_ui/material_ui.dart' show ListTile;

import 'dart:io';

import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:wizard/src/ui/screens/wizard_screen.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_branding.dart';

import 'wizard_test_support.dart';

void main() {
  testWidgets('statistics on and declining error reports stay independent', (
    tester,
  ) async {
    final directory = await tester.runAsync(
      () => Directory.systemTemp.createTemp('wizard-statistics-'),
    );
    if (directory == null) fail('Could not create test directory');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => directory.path,
    );
    addTearDown(() async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
      await directory.delete(recursive: true);
    });
    final repository = FakeWizardRepository();
    await pumpWizard(
      tester,
      BlocProvider(
        create: (_) => buildWizardBloc(repository, FakePermissions()),
        child: WizardScreen(
          branding: testBranding,
          exchangeAllowed: false,
          backgroundTasksAvailable: false,
        ),
      ),
    );
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    final reports = find.descendant(
      of: find.ancestor(
        of: find.text('Send error reports'),
        matching: find.byType(ListTile),
      ),
      matching: find.byType(BullSwitch),
    );
    final statistics = find.descendant(
      of: find.ancestor(
        of: find.text('Share usage statistics'),
        matching: find.byType(ListTile),
      ),
      matching: find.byType(BullSwitch),
    );
    expect(tester.widget<BullSwitch>(statistics).value, isFalse);
    expect(tester.widget<BullSwitch>(reports).value, isFalse);
    await _toggle(tester, statistics, true);
    expect(tester.widget<BullSwitch>(reports).value, isFalse);
    await tester.ensureVisible(reports);
    await tester.tap(reports);
    await tester.pumpAndSettle();
    expect(tester.widget<BullSwitch>(statistics).value, isTrue);
    await _toggle(tester, statistics, false);
    expect(tester.widget<BullSwitch>(reports).value, isTrue);
    expect(repository.pending, isNull);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get started'));
    await tester.pump();
    expect(repository.pending?.reportingConsent, isTrue);
  });
}

/// Taps the statistics switch and waits for its real file write: the marker IO
/// only advances when real time passes and fake async is pumped in turn.
Future<void> _toggle(WidgetTester tester, Finder switchTile, bool on) async {
  await tester.ensureVisible(switchTile);
  await tester.pumpAndSettle();
  await tester.tap(switchTile);
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    final tile = tester.widget<BullSwitch>(switchTile);
    if (tile.value == on && tile.onChanged != null) return;
  }
  fail('The statistics switch never settled on $on');
}
