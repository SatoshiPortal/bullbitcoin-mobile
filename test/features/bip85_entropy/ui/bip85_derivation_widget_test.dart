import 'package:bip85/bip85.dart';
// Regression coverage for security audit #2644: copied derivations must
// expire even after their screen closes. Entropy derivation/controller
// lifetime is outside this clipboard mitigation.

import 'package:secrets/bip85.dart';
import 'package:bip85/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Derivation extends Fake implements Bip85Derivation {
  @override
  final String path;
  @override
  final String? alias;
  @override
  final Bip85Status status;
  @override
  final Bip85Application application;
  @override
  int get index => 0;
  @override
  String get parentFingerprint => '0a1b2c3d';

  _Derivation({
    required this.path,
    required this.alias,
    required this.status,
    required this.application,
  });
}

void main() {
  testWidgets('leaving the derivation screen still clears its copied value', (
    tester,
  ) async {
    const privacyChannel = MethodChannel(
      'com.flutterplaza.no_screenshot_methods',
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      privacyChannel,
      (_) async => true,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        privacyChannel,
        null,
      ),
    );
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String?;
        }
        if (call.method == 'Clipboard.getData') return {'text': clipboard};
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: [
          Bip85Localizations.delegate,
          ...appLocalizationsDelegates,
        ],
        supportedLocales: const [Locale('en')],
        home: Scaffold(
          body: Bip85DerivationWidget(
            derivation: _Derivation(
              path: 'test-path',
              alias: 'test',
              status: Bip85Status.active,
              application: Bip85Application.hex,
            ),
            entropy: 'test-only-value',
            canCopy: () => true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final loc = Bip85Localizations.of(
      tester.element(find.byType(Bip85DerivationWidget)),
    );
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(loc.bip85CopySemanticLabel));
    await tester.pump();
    expect(clipboard, 'test-only-value');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
    expect(clipboard, '');
  });
}
