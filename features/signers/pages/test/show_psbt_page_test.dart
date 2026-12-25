import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:signers_pages/signers_pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final withOptions in [true, false]) {
    testWidgets('signer handoff exposes resolved options ($withOptions)', (
      tester,
    ) async {
      final actions = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            SignersLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          theme: ThemeData(extensions: testBullExtensions),
          home: ShowPsbtPage(
            qrBuilder: withOptions
                ? (context, label) => Text('QR slot: $label')
                : null,
            onBack: () => actions.add('back'),
            onDone: () => actions.add('done'),
            onNfc: withOptions ? () => actions.add('nfc') : null,
            onInstructions: withOptions
                ? () => actions.add('instructions')
                : null,
          ),
        ),
      );
      expect(
        find.text('QR slot: QR Code'),
        withOptions ? findsOneWidget : findsNothing,
      );
      if (withOptions) {
        await tester.tap(find.text('Sign via NFC'));
        await tester.tap(find.text('Instructions'));
      } else {
        expect(find.text('Sign via NFC'), findsNothing);
        expect(find.text('Instructions'), findsNothing);
      }
      await tester.tap(find.text("I'm done"));
      await tester.tap(find.byTooltip('Back'));
      expect(actions, [
        if (withOptions) ...['nfc', 'instructions'],
        'done',
        'back',
      ]);
    });
  }
}
