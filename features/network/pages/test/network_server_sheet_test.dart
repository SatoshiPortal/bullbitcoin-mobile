import 'package:network_pages/network_pages.dart'
    show NetworkServerEncryptionOption;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart' show BullSwitchField;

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
}
