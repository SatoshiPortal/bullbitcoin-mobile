import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAccountDeletionSheet,
        ExchangeAuthPage,
        ExchangeDeleteAccountEntry,
        ExchangeKycPage,
        ExchangeLocalizations,
        ExchangeSettingsPage;

import 'dart:ui' show Tristate;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (theme, scale) in [
    for (final theme in AppThemeType.values)
      for (final scale in [1.0, 2.0]) (theme, scale),
  ]) {
    Future<void> pump(WidgetTester tester, Widget home) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      return tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(theme),
          localizationsDelegates: const [
            ExchangeLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child ?? const SizedBox.shrink(),
          ),
          home: home,
        ),
      );
    }

    testWidgets(
      'auth mounts the host slot below the progress bar in $theme at $scale',
      (tester) async {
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
      },
    );

    testWidgets(
      'auth announces the heading before enabled retry in $theme at $scale',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await pump(
            tester,
            ExchangeAuthPage.unavailable(
              title: 'BULL Exchange',
              message: 'Trading is unavailable.',
              retryLabel: 'Retry',
              onExit: () {},
              onRetry: () {},
            ),
          );
          final heading = find.bySemanticsLabel('BULL Exchange');
          final message = find.text('Trading is unavailable.');
          final retry = find.bySemanticsLabel('Retry');
          expect(tester.getSemantics(heading).flagsCollection.isHeader, isTrue);
          expect(
            tester.getSemantics(retry).flagsCollection.isEnabled,
            Tristate.isTrue,
          );
          expect(
            tester.getTopLeft(heading).dy,
            lessThan(tester.getTopLeft(message).dy),
          );
          expect(
            tester.getTopLeft(message).dy,
            lessThan(tester.getTopLeft(retry).dy),
          );
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('auth failure keeps the same chrome in $theme at $scale', (
      tester,
    ) async {
      const message = 'Could not load sign-in. Tap to retry.';
      await pump(
        tester,
        ExchangeAuthPage.failure(
          error: message,
          retryLabel: 'Retry',
          onExit: () {},
          onRetry: () {},
        ),
      );
      _expectFailureChrome(tester, message, closeExtent: 48);
      expect(tester.takeException(), isNull);
    });

    testWidgets('verification keeps close before retry in $theme at $scale', (
      tester,
    ) async {
      var retries = 0;
      var exits = 0;
      final semantics = tester.ensureSemantics();
      try {
        await pump(
          tester,
          Scaffold(
            extendBodyBehindAppBar: true,
            body: ExchangeKycPage.failure(
              message: 'Verification failed',
              onClose: () => exits++,
              onRetry: () => retries++,
            ),
          ),
        );
        final close = find.byTooltip('Close');
        final retry = find.widgetWithText(BullButton, 'Retry');
        _expectFailureChrome(tester, 'Verification failed', closeExtent: 48);
        await tester.tap(close);
        await tester.tap(retry);
        expect((exits, retries), (1, 1));
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets(
      'settings keeps the deletion slot after account rows in $theme at $scale',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await pump(
            tester,
            ExchangeSettingsPage(
              title: 'Exchange',
              switchTitle: 'Exchange features',
              switchSubtitle: 'Turning this off signs you out',
              enabled: true,
              onChanged: (_) {},
              sections: [
                (
                  key: null,
                  title: 'Account',
                  entries: [
                    (
                      icon: Icons.account_circle_outlined,
                      label: 'Account information',
                      subtitle: null,
                      onTap: () {},
                    ),
                    (
                      icon: Icons.security_outlined,
                      label: 'Security',
                      subtitle: null,
                      onTap: null,
                    ),
                  ],
                ),
              ],
              accountActions: ExchangeDeleteAccountEntry(
                label: 'Delete Account',
                onTap: () {},
              ),
              onBack: () {},
            ),
          );
          final title = find.bySemanticsLabel('Exchange');
          final account = find.bySemanticsLabel('Account information');
          final security = find.bySemanticsLabel('Security');
          final deletion = find.bySemanticsLabel('Delete Account');
          final rows = find.byType(BullListRow);
          expect(tester.widgetList<BullListRow>(rows).map((row) => row.title), [
            'Exchange features',
            'Account information',
            'Security',
            'Delete Account',
          ]);
          for (var index = 1; index < 4; index++) {
            final bounds = tester.getRect(rows.at(index));
            expect(bounds.height, greaterThanOrEqualTo(48));
          }
          expect(tester.getSemantics(title).flagsCollection.isHeader, isTrue);
          expect(
            tester
                .getSemantics(account)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
            isTrue,
          );
          expect(
            tester
                .getSemantics(security)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
            isFalse,
          );
          expect(
            tester.getTopLeft(account).dy,
            lessThan(tester.getTopLeft(security).dy),
          );
          expect(
            tester.getTopLeft(security).dy,
            lessThan(tester.getTopLeft(deletion).dy),
          );
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'account confirmation exposes named actions in $theme at $scale',
      (tester) async {
        var canceled = 0;
        var confirmed = 0;
        final semantics = tester.ensureSemantics();
        try {
          await pump(
            tester,
            Scaffold(
              body: ExchangeAccountDeletionSheet(
                title: 'Delete Account',
                description: 'Confirm your request for account deletion.',
                cancelLabel: 'Cancel',
                confirmLabel: 'Delete Account',
                onCancel: () => canceled++,
                onConfirm: () => confirmed++,
              ),
            ),
          );
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await tester.tap(find.bySemanticsLabel('Cancel'));
          await tester.tap(
            find.descendant(
              of: find.byType(BullButton),
              matching: find.bySemanticsLabel('Delete Account'),
            ),
          );
          expect((canceled, confirmed), (1, 1));
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}

/// Close, then the failure in red, then a retry button the width of the
/// page: the shared exchange failure panel.
void _expectFailureChrome(
  WidgetTester tester,
  String message, {
  required double closeExtent,
}) {
  final types = tester
      .widgetList(
        find.byWidgetPredicate(
          (widget) =>
              widget is BullFadingLinearProgress ||
              widget is CloseButton ||
              widget is BullButton,
        ),
      )
      .map((widget) => widget.runtimeType)
      .toList();
  expect(types, [BullFadingLinearProgress, CloseButton, BullButton]);
  final close = tester.getRect(find.byTooltip('Close'));
  final text = tester.getRect(find.text(message));
  final retry = tester.getRect(find.byType(BullButton));
  expect(close.size, Size.square(closeExtent));
  expect(text.top, greaterThan(close.bottom));
  expect(retry.top, greaterThan(text.bottom));
  expect(retry.height, greaterThanOrEqualTo(48));
  final context = tester.element(find.text(message));
  expect(
    tester.widget<Text>(find.text(message)).style?.color,
    context.bull.error,
  );
}
