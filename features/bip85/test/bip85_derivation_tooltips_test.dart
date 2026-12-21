import 'package:bip85/generated/l10n/bip85_localizations.dart';
import 'package:bip85/src/bip85_derivation_widget.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:secrets/bip85.dart';

class _FakeDerivation extends Fake implements Bip85Derivation {
  _FakeDerivation({required this.status});

  @override
  final Bip85Status status;

  @override
  String get path => "m/83696968'/39'/0'/12'/0'";

  @override
  Bip85Application get application => Bip85Application.bip39;

  @override
  String? get alias => null;
}

void main() {
  const fakeEntropy = 'fixture-not-a-real-secret-value';

  Widget wrap(Widget child) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    localizationsDelegates: [
      Bip85Localizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: Bip85Localizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('active derivation exposes localized tooltips without entropy', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        Bip85DerivationWidget(
          derivation: _FakeDerivation(status: Bip85Status.active),
          entropy: fakeEntropy,
          canCopy: () => false,
          onAliasChanged: (_, _) async {},
          onDerivationRevoked: (_) async {},
        ),
      ),
    );

    expect(find.byTooltip('Revoke derivation'), findsOneWidget);
    expect(find.byTooltip('Edit alias'), findsOneWidget);
    expect(find.byTooltip('Show derived entropy'), findsOneWidget);
    expect(find.bySemanticsLabel('Copy derived entropy'), findsOneWidget);
    expect(find.bySemanticsLabel(fakeEntropy), findsNothing);

    await tester.tap(find.byTooltip('Edit alias'));
    await tester.pump();
    expect(find.byTooltip('Save alias'), findsOneWidget);

    await tester.tap(find.byTooltip('Show derived entropy'));
    await tester.pump();
    expect(find.byTooltip('Hide derived entropy'), findsOneWidget);
    expect(find.bySemanticsLabel(fakeEntropy), findsNothing);
  });

  testWidgets('revoked derivation exposes activate tooltip', (tester) async {
    await tester.pumpWidget(
      wrap(
        Bip85DerivationWidget(
          derivation: _FakeDerivation(status: Bip85Status.revoked),
          entropy: fakeEntropy,
          canCopy: () => false,
          onDerivationActivated: (_) async {},
        ),
      ),
    );

    expect(find.byTooltip('Activate derivation'), findsOneWidget);
  });
}
