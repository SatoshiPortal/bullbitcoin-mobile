import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullSpacing, bullUiLocalizationsDelegates;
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
        await tester.tap(find.text('SIGN VIA NFC'));
        await tester.tap(find.text('INSTRUCTIONS'));
      } else {
        expect(find.text('SIGN VIA NFC'), findsNothing);
        expect(find.text('INSTRUCTIONS'), findsNothing);
      }
      await tester.tap(find.text("I'M DONE"));
      await tester.tap(find.byTooltip('Back'));
      expect(actions, [
        if (withOptions) ...['nfc', 'instructions'],
        'done',
        'back',
      ]);
    });
  }

  testWidgets('ShowPsbtPage pins primary action at viewport bottom', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          SignersLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: testBullThemeData(Brightness.light),
        home: ShowPsbtPage(
          onDone: () {},
          qrBuilder: (_, _) => const SizedBox(height: 400, width: 300),
          onNfc: () {},
          onInstructions: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final doneButton = find.byType(BullButton).last;
    final bottom = tester.getBottomLeft(doneButton).dy;
    expect(bottom, greaterThanOrEqualTo(320 - BullSpacing.lg - 8));
    expect(bottom, lessThanOrEqualTo(320));
  });
}
