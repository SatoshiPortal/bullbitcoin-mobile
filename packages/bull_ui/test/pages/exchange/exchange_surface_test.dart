import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in AppThemeType.values) {
    Future<void> pump(WidgetTester tester, Widget home) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(theme),
        localizationsDelegates: bullUiLocalizationsDelegates,
        home: home,
      ),
    );

    testWidgets('auth mounts the host slot below the progress bar in $theme', (
      tester,
    ) async {
      const slot = ValueKey('external sign-in');
      await pump(
        tester,
        const ExchangeAuthPage.browsing(content: SizedBox.expand(key: slot)),
      );
      final progress = find.byType(BullFadingLinearProgress);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(
        tester.widget<BullFadingLinearProgress>(progress).trigger,
        isFalse,
      );
      expect(
        tester.getTopLeft(find.byKey(slot)).dy,
        tester.getBottomLeft(progress).dy,
      );
      expect(tester.getSize(find.byKey(slot)).height, greaterThan(500));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'verification uses the same surface and wires retry in $theme',
      (tester) async {
        var retries = 0;
        var exits = 0;
        await pump(
          tester,
          ExchangeDashboardSurface(
            body: ExchangeKycPage.failure(
              message: 'Verification failed',
              onClose: () => exits++,
              onRetry: () => retries++,
            ),
          ),
        );
        await tester.tap(find.byTooltip('Close'));
        await tester.tap(find.text('Verification failed'));
        expect((exits, retries), (1, 1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('dashboard error wires exit and retry in $theme', (
      tester,
    ) async {
      var retries = 0;
      var exits = 0;
      await pump(
        tester,
        ExchangeDashboardSurface(
          body: ExchangeDashboardStatus.failure(
            message: 'Account unavailable',
            retryLabel: 'Retry',
            onExit: () => exits++,
            onRetry: () => retries++,
          ),
        ),
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.tap(find.text('Retry'));
      expect((exits, retries), (1, 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('default wallet field lays out outcome and retry in $theme', (
      tester,
    ) async {
      var retries = 0;
      await pump(
        tester,
        ExchangeDefaultWalletsPage(
          title: 'Default Bitcoin Wallets',
          onBack: () {},
          editor: ExchangeDefaultWalletsEditor(
            bitcoin: ExchangeWalletField(
              label: 'Bitcoin Address',
              destination: const BullText('Destination slot'),
              error: 'Unknown outcome',
              checkAgain: (label: 'Check again', onPressed: () => retries++),
            ),
            lightning: const BullText('Lightning'),
            liquid: const BullText('Liquid'),
          ),
        ),
      );
      final outcome = tester.getTopLeft(find.text('Unknown outcome')).dy;
      expect(
        outcome,
        greaterThan(tester.getBottomLeft(find.text('Destination slot')).dy),
      );
      expect(outcome, lessThan(tester.getTopLeft(find.text('Check again')).dy));
      await tester.tap(find.text('Check again'));
      expect(retries, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('account confirmation exposes named actions in $theme', (
      tester,
    ) async {
      var canceled = 0;
      var confirmed = 0;
      final semantics = tester.ensureSemantics();
      try {
        await pump(
          tester,
          Scaffold(
            body: ExchangeAccountConfirmationSheet(
              icon: Icons.logout,
              title: 'Confirm Logout',
              description: 'Sign back in to access the exchange.',
              descriptionMaxLines: 4,
              cancelLabel: 'Cancel',
              confirmLabel: 'Logout',
              onCancel: () => canceled++,
              onConfirm: () => confirmed++,
            ),
          ),
        );
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.tap(find.bySemanticsLabel('Cancel'));
        await tester.tap(find.bySemanticsLabel('Logout'));
        expect((canceled, confirmed), (1, 1));
      } finally {
        semantics.dispose();
      }
    });
  }
}
