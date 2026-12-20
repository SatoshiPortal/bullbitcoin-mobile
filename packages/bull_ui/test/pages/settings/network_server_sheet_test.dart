import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_app.dart';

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

    await tester.tap(find.text('Enable SSL'));
    await tester.pump();
    expect(enabled, isTrue);
    expect(find.bySemanticsLabel('Enable SSL'), findsOneWidget);

    semantics.dispose();
  });
}
