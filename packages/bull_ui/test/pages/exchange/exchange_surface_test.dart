import 'dart:ui' show Tristate;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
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
          localizationsDelegates: bullUiLocalizationsDelegates,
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
        ExchangeAuthPage.failure(error: message, onExit: () {}, onRetry: () {}),
      );
      _expectFailureChrome(tester, message, closeExtent: 40);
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
        final retry = find.bySemanticsLabel('Verification failed');
        _expectFailureChrome(tester, 'Verification failed', closeExtent: 48);
        expect(
          tester.getBottomLeft(close).dy,
          lessThanOrEqualTo(tester.getTopLeft(find.byType(BullInfoCard)).dy),
        );
        expect(
          tester
              .getSemantics(retry)
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
        );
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
          final rows = find.byType(BullSettingsEntryItem);
          expect(
            tester
                .widgetList<BullSettingsEntryItem>(rows)
                .map((row) => row.title),
            ['Account information', 'Security', 'Delete Account'],
          );
          for (var index = 0; index < 3; index++) {
            final row = rows.at(index);
            final context = tester.element(row);
            final bounds = tester.getRect(row);
            expect(bounds.left, 16);
            expect(bounds.width, 358);
            expect(bounds.height, greaterThanOrEqualTo(48));
            final label = tester.widget<Text>(
              find.descendant(
                of: row,
                matching: find.text(
                  tester.widget<BullSettingsEntryItem>(row).title,
                ),
              ),
            );
            expect(
              label.style,
              context.bullType.body.copyWith(
                color: context.bull.onSurface,
                fontWeight: FontWeight.w600,
              ),
            );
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

({List<Type> types, Rect close, Rect retry, TextStyle? style}) _failureChrome(
  WidgetTester tester,
  String message,
) => (
  types: tester
      .widgetList(
        find.byWidgetPredicate(
          (widget) =>
              widget is BullFadingLinearProgress ||
              widget is CloseButton ||
              widget is BullInfoCard,
        ),
      )
      .map((widget) => widget.runtimeType)
      .toList(),
  close: tester.getRect(find.byTooltip('Close')),
  retry: tester.getRect(find.byType(BullInfoCard)),
  style: tester.widget<Text>(find.text(message)).style,
);

void _expectFailureChrome(
  WidgetTester tester,
  String message, {
  required double closeExtent,
}) {
  final chrome = _failureChrome(tester, message);
  final context = tester.element(find.byType(BullInfoCard));
  expect(chrome.types, [BullFadingLinearProgress, CloseButton, BullInfoCard]);
  expect(chrome.close.size, Size.square(closeExtent));
  expect(chrome.retry.width, 390);
  expect(chrome.retry.height, greaterThanOrEqualTo(48));
  expect(chrome.retry.top - chrome.close.bottom, (48 - closeExtent) / 2);
  final style = context.bullType.body.copyWith(
    color: context.bull.onSurfaceVariant,
    fontWeight: FontWeight.normal,
  );
  expect(chrome.style?.fontSize, style.fontSize);
  expect(chrome.style?.fontFamily, style.fontFamily);
  expect(chrome.style?.color, style.color);
  expect(chrome.style?.fontWeight, style.fontWeight);
}
