import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:startup/startup.dart';

/// The rescue branch still needs a terminal screen when a directory it depends
/// on cannot be resolved: the generic init error screen is not the rescue's
/// safety copy and its backup section advises a reinstall.
void main() {
  testWidgets(
    'the directory-independent terminal screen keeps the safety copy',
    (tester) async {
      var retries = 0;
      await tester.pumpWidget(
        LegacyRescueFeature.unavailable(
          onRetry: () => retries++,
          onContactSupport: (context, {message}) {},
        ).screen(),
      );
      await tester.pump();

      expect(find.text('We can’t read your old wallets'), findsOneWidget);
      expect(find.text('Do not uninstall this app'), findsOneWidget);
      expect(
        find.text(
          'Contact support. Do not uninstall the app, erase its data or reset your phone.',
        ),
        findsOneWidget,
      );
      expect(find.text('Contact support'), findsOneWidget);
      expect(find.text('Check storage again'), findsOneWidget);
      expect(
        find.textContaining('reinstall', findRichText: true),
        findsNothing,
        reason: 'no reinstall advice before a backup was proven',
      );
      expect(
        find.text(
          'Nothing on this screen changes or deletes your wallet data.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Check storage again'));
      expect(retries, 1);
    },
  );

  testWidgets('the directory-independent terminal screen never pops', (
    tester,
  ) async {
    await tester.pumpWidget(
      LegacyRescueFeature.unavailable(
        onRetry: () {},
        onContactSupport: (context, {message}) {},
      ).screen(),
    );
    await tester.pump();

    final popScope = tester.widget<PopScope<Object?>>(
      find.byKey(const Key('legacyRescuePopScope')),
    );
    expect(popScope.canPop, isFalse);
  });
}
