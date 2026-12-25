import 'package:access_pages/access_pages.dart'
    show AccessLocalizations, PinUnlockPage;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('localized cooldown takes priority over an incorrect PIN', (
    tester,
  ) async {
    Future<void> pump({required int attempts, int cooldown = 0}) =>
        tester.pumpWidget(
          MaterialApp(
            locale: const Locale('fr'),
            supportedLocales: AccessLocalizations.supportedLocales,
            localizationsDelegates: AccessLocalizations.localizationsDelegates,
            theme: testBullThemeData(Brightness.light),
            home: PinUnlockPage(
              pinField: const SizedBox.shrink(),
              failedAttempts: attempts,
              cooldownSeconds: cooldown,
              onDigit: (_) {},
              onBackspace: () {},
              onSubmit: () {},
            ),
          ),
        );

    await pump(attempts: 1);
    final copy = AccessLocalizations.of(
      tester.element(find.byType(PinUnlockPage)),
    );
    expect(copy.localeName, 'fr');
    final incorrect = copy.appUnlockIncorrectPinError(
      1,
      copy.appUnlockAttemptSingular,
    );
    expect(find.text(incorrect), findsOneWidget);

    await pump(attempts: 1, cooldown: 12);
    expect(find.text(copy.appUnlockTryAgainIn(12)), findsOneWidget);
    expect(find.text(incorrect), findsNothing);

    await pump(attempts: 2);
    expect(
      find.text(
        copy.appUnlockIncorrectPinError(2, copy.appUnlockAttemptPlural),
      ),
      findsOneWidget,
    );
  });
}
