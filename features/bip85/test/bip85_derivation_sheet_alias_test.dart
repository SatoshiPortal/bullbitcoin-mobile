import 'package:bip85/bip85.dart' show Bip85Localizations;
import 'package:bip85/src/bip85_derivation_sheet.dart';
import 'package:bip85/src/domain/bip85_failure.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show Err, Ok, Result;
import 'package:secrets/bip85.dart';

const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

class _FakeDerivation extends Fake implements Bip85Derivation {
  @override
  String get path => "128169'/16'/0'";

  @override
  String? get alias => 'Original';

  @override
  Bip85Status get status => Bip85Status.active;

  @override
  Bip85Application get application => Bip85Application.hex;

  @override
  int get index => 0;

  @override
  String get parentFingerprint => '0a1b2c3d';
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (_) async => true);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  testWidgets('keeps previous alias and shows error when alias save fails', (
    tester,
  ) async {
    Result<void, Bip85Failure> nextResult = const Err(Bip85OperationFailure());

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          Bip85Localizations.delegate,
          ...bullUiLocalizationsDelegates,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: Bip85Localizations.supportedLocales,
        home: Scaffold(
          body: Bip85DerivationSheet(
            derivation: _FakeDerivation(),
            entropy: 'a1b2c3d4',
            canCopy: () => true,
            onAliasChanged: (_, _) async => nextResult,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Original'), findsWidgets);
    expect(
      tester.getSize(find.byType(TextField)).height,
      greaterThanOrEqualTo(48),
    );

    expect(find.byTooltip('Edit alias'), findsNothing);
    await tester.tap(find.byType(TextField));
    await tester.pump();

    await tester.enterText(find.byType(TextField), '  Updated  ');
    await tester.tap(find.bySemanticsLabel('Save alias'));
    await tester.pumpAndSettle();

    // Failed save shows error and does not replace the stored alias.
    expect(find.text('Oops! Something went wrong'), findsOneWidget);
    expect(find.text('  Updated  '), findsOneWidget);

    // Cancel editing and verify the displayed alias is still Original.
    await tester.tap(find.bySemanticsLabel('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Original'), findsWidgets);
    expect(find.text('  Updated  '), findsNothing);

    // Now succeed and verify the alias updates.
    nextResult = const Ok(null);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '  Updated  ');
    await tester.tap(find.bySemanticsLabel('Save alias'));
    await tester.pumpAndSettle();

    expect(find.text('Updated'), findsWidgets);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'Updated',
    );
  });
}
