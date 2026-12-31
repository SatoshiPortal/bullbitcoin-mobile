import 'package:network_pages/network_pages.dart'
    show
        ElectrumAdvancedSheet,
        NetworkLocalizations,
        NetworkServerEncryptionOption;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullSpacing, BullSwitchField, bullUiLocalizationsDelegates;

void main() {
  testWidgets('the SSL row toggles from its label and is named once', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var enabled = false;
    await tester.pumpWidget(
      wrapWithTheme(
        StatefulBuilder(
          builder: (context, setState) => NetworkServerEncryptionOption(
            label: 'Enable SSL',
            caption: 'Use SSL for secure connections',
            value: enabled,
            onChanged: (value) => setState(() => enabled = value),
          ),
        ),
      ),
    );

    final field = find.byType(BullSwitchField);
    expect(field, findsOneWidget);
    expect(tester.getSize(field).height, greaterThanOrEqualTo(64));
    expect(find.text('Use SSL for secure connections'), findsOneWidget);
    await tester.tap(find.text('Enable SSL'));
    await tester.pump();
    expect(enabled, isTrue);
    expect(find.bySemanticsLabel('Enable SSL'), findsOneWidget);

    semantics.dispose();
  });

  testWidgets('ElectrumAdvancedSheet pins primary action at viewport bottom', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [
          NetworkLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: testBullThemeData(Brightness.light),
        home: Material(
          child: ElectrumAdvancedSheet(
            saved: (
              stopGap: '20',
              timeout: '5',
              retry: '5',
              validateDomain: true,
            ),
            stopGapMax: 10000,
            timeoutMax: 300,
            saving: false,
            error: null,
            onTor: null,
            onSave: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final saveButton = find.byType(BullButton).last;
    final bottom = tester.getBottomLeft(saveButton).dy;
    expect(bottom, greaterThanOrEqualTo(320 - BullSpacing.lg - 8));
    expect(bottom, lessThanOrEqualTo(320));
  });
}
