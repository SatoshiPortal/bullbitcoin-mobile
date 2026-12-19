import 'dart:io';

import 'package:bull_logger/bull_logger.dart' as bull_logger;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart' show Language;
import 'package:startup/generated/l10n/startup_localizations.dart';
import 'package:startup/startup.dart';

void main() {
  late Directory logsDir;

  setUp(() {
    // Keep log actions away from the working directory.
    logsDir = Directory.systemTemp.createTempSync('startup_error_views_');
    bull_logger.log = bull_logger.Logger.replace(directory: logsDir);
  });

  tearDown(() {
    BullSnackBar.dismiss();
    logsDir.deleteSync(recursive: true);
  });

  group('AppInitErrorView', () {
    Widget screen({
      Object error = const LegacyImportUnavailable(),
      VoidCallback? onRetry,
      void Function(BuildContext)? onMachineTranslationSelected,
    }) => BullSupportScope(
      onContactSupport: (_, {message}) {},
      child: AppInitErrorView(
        error: error,
        onRetry: onRetry,
        onMachineTranslationSelected: onMachineTranslationSelected,
      ),
    );

    testWidgets('retry runs once until a new retry is provided', (
      tester,
    ) async {
      _setDisplay(tester);
      var attempts = 0;
      await tester.pumpWidget(screen(onRetry: () => attempts++));
      final loc = _loc(tester);
      final button = _cta(loc.retry);
      await tester.tap(button);
      await tester.pump();
      await tester.tap(button);
      expect(attempts, 1);

      await tester.pumpWidget(screen(onRetry: () => attempts++));
      await tester.tap(button);
      expect(attempts, 2);
    });

    testWidgets('retry is the one primary action when available', (
      tester,
    ) async {
      _setDisplay(tester);
      await tester.pumpWidget(screen(onRetry: () {}));
      final loc = _loc(tester);
      expect(_primaryActions(tester), [loc.retry]);
      expect(_actions(tester), [
        loc.retry,
        loc.appInitErrorContactSupportButton,
        loc.appInitErrorShareLogsButton,
        loc.appInitErrorMoreOptionsButton,
      ]);
      // Visible CTAs are uppercase, their semantic labels keep their casing.
      expect(find.text(loc.retry.toUpperCase()), findsOneWidget);
    });

    testWidgets('contact support runs the scope action', (tester) async {
      _setDisplay(tester);
      final drafts = <String?>[];
      await tester.pumpWidget(
        BullSupportScope(
          onContactSupport: (_, {message}) => drafts.add(message),
          child: AppInitErrorView(error: StateError('boom'), onRetry: () {}),
        ),
      );
      await tester.tap(_cta(_loc(tester).appInitErrorContactSupportButton));
      expect(drafts, [null]);
    });

    testWidgets('contact support is disabled without a support scope', (
      tester,
    ) async {
      _setDisplay(tester);
      await tester.pumpWidget(AppInitErrorView(error: StateError('boom')));
      final support = tester.widget<BullButton>(
        _cta(_loc(tester).appInitErrorContactSupportButton),
      );
      expect(support.disabled, isTrue);
    });

    testWidgets('without retry, contact support becomes the primary action', (
      tester,
    ) async {
      _setDisplay(tester);
      var contacted = 0;
      await tester.pumpWidget(
        BullSupportScope(
          onContactSupport: (_, {message}) => contacted++,
          child: AppInitErrorView(error: StateError('boom')),
        ),
      );
      final loc = _loc(tester);
      expect(_actions(tester), [
        loc.appInitErrorContactSupportButton,
        loc.appInitErrorShareLogsButton,
        loc.appInitErrorMoreOptionsButton,
      ]);
      expect(_primaryActions(tester), [loc.appInitErrorContactSupportButton]);
      await tester.tap(_cta(loc.appInitErrorContactSupportButton));
      expect(contacted, 1);
    });

    testWidgets('keeps the backup guidance as headed sections', (tester) async {
      _setDisplay(tester);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(screen());
      final loc = _loc(tester);
      expect(find.byType(BullIconBox), findsNWidgets(2));
      for (final badge in find.byType(BullIconBox).evaluate()) {
        expect(tester.getSize(find.byWidget(badge.widget)), const Size(52, 52));
      }
      expect(tester.widget<Divider>(find.byType(Divider)).thickness, 1);
      for (final (title, message) in [
        (loc.appInitErrorHasBackupTitle, loc.appInitErrorHasBackupMessage),
        (loc.appInitErrorNoBackupTitle, loc.appInitErrorNoBackupMessage),
      ]) {
        expect(find.text(message), findsOneWidget);
        expect(
          tester.getSemantics(find.text(title)),
          matchesSemantics(label: title, isHeader: true),
        );
      }
      handle.dispose();
    });

    testWidgets('renders a headed bar and a plain accessible language chip', (
      tester,
    ) async {
      _setDisplay(tester);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(screen());

      final title = _loc(tester).appInitErrorTitle;
      final titleText = find.text(title.toUpperCase());
      final titleStyle = tester
          .renderObject<RenderParagraph>(titleText)
          .text
          .style;
      expect(titleStyle, tester.element(titleText).bullType.compactHeading);
      expect(titleStyle?.fontSize, 20);
      expect(titleStyle?.letterSpacing, 0);
      expect(
        tester.getSemantics(titleText),
        matchesSemantics(label: title, isHeader: true),
      );
      expect(find.byType(BackButton), findsNothing);
      expect(find.byType(CloseButton), findsNothing);

      final languageText = find.text('ENGLISH');
      final languageStyle = tester
          .renderObject<RenderParagraph>(languageText)
          .text
          .style;
      expect(languageStyle?.fontSize, 12);
      expect(languageStyle?.fontWeight, FontWeight.w700);
      expect(languageStyle?.letterSpacing, 1);
      expect(
        languageStyle?.color,
        tester.element(languageText).bull.primaryText,
      );
      expect(find.bySemanticsLabel('English'), findsOneWidget);
      final menu = find.byType(BullPickerMenu<Language>);
      final surface = find.byWidget(
        tester.widget<BullPickerMenu<Language>>(menu).child,
      );
      for (final decoration in [DecoratedBox, ColoredBox]) {
        expect(
          find.descendant(
            of: surface,
            matching: find.byType(decoration),
            matchRoot: true,
          ),
          findsNothing,
        );
      }
      final target = tester.getRect(menu);
      expect(target.height, greaterThanOrEqualTo(48));
      expect(target.width, greaterThanOrEqualTo(48));
      expect(tester.getTopLeft(languageText).dx, target.left);
      expect(tester.getTopRight(find.byType(BullGlyph)).dx, target.right);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    for (final brightness in Brightness.values) {
      testWidgets('keeps its dark theme with a ${brightness.name} OS', (
        tester,
      ) async {
        _setDisplay(tester);
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await tester.pumpWidget(screen());
        final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(app.theme!.brightness, Brightness.dark);
        expect(
          find.text(_loc(tester).appInitErrorTitle.toUpperCase()),
          findsOneWidget,
        );
      });
    }

    testWidgets('language picker translates and warns on machine '
        'translation', (tester) async {
      _setDisplay(tester);
      final warned = <BuildContext>[];
      await tester.pumpWidget(screen(onMachineTranslationSelected: warned.add));
      final en = _loc(tester);
      await tester.tap(find.text('ENGLISH'));
      await tester.pumpAndSettle();
      final french = find.text('Français');
      await tester.scrollUntilVisible(
        french,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(french);
      await tester.pumpAndSettle();

      expect(warned, hasLength(1));
      final fr = lookupStartupLocalizations(const Locale('fr'));
      expect(fr.appInitErrorTitle, isNot(en.appInitErrorTitle));
      expect(find.text(fr.appInitErrorTitle.toUpperCase()), findsOneWidget);
    });

    testWidgets('more options expose export, delete and details', (
      tester,
    ) async {
      _setDisplay(tester);
      const example = 'Example startup failure';
      await tester.pumpWidget(screen(error: StateError(example)));
      final loc = _loc(tester);
      // Export, delete and error details live behind More options only.
      expect(find.text(loc.appInitErrorExportLogsButton), findsNothing);
      expect(find.text(loc.deleteLogsTitle), findsNothing);
      expect(find.text(loc.appInitErrorDetailsToggle), findsNothing);

      await tester.tap(_cta(loc.appInitErrorMoreOptionsButton));
      await tester.pumpAndSettle();
      expect(find.text(loc.appInitErrorLogsSheetTitle), findsOneWidget);
      expect(
        find.widgetWithText(BullListRow, loc.appInitErrorShareLogsButton),
        findsNothing,
      );
      for (final label in [
        loc.appInitErrorExportLogsButton,
        loc.deleteLogsTitle,
        loc.appInitErrorDetailsToggle,
      ]) {
        expect(
          find.widgetWithText(BullListRow, label),
          findsOneWidget,
          reason: label,
        );
      }

      const details = 'Bad state: $example';
      expect(find.text(details), findsNothing);
      await tester.tap(find.text(loc.appInitErrorDetailsToggle));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SelectableText, details), findsOneWidget);
      await tester.tap(find.text(loc.appInitErrorDetailsToggle));
      await tester.pumpAndSettle();
      expect(find.text(details), findsNothing);
    });

    testWidgets('deleting logs closes the sheet and confirms', (tester) async {
      _setDisplay(tester);
      final logs = File('${logsDir.path}/bull_logs.tsv')
        ..writeAsStringSync('entry-before-delete\n');
      await tester.pumpWidget(screen());
      final loc = _loc(tester);
      await tester.tap(_cta(loc.appInitErrorMoreOptionsButton));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text(loc.deleteLogsTitle));
        await _until(
          () => find.text(loc.logsDeletedMessage).evaluate().isNotEmpty,
          pump: tester.pump,
        );
      });
      expect(logs.readAsStringSync(), isNot(contains('entry-before-delete')));
      await tester.pumpAndSettle();
      expect(find.text(loc.appInitErrorLogsSheetTitle), findsNothing);
      expect(find.text(loc.logsDeletedMessage), findsOneWidget);
    });

    testWidgets('sharing logs reports a failure to share', (tester) async {
      _setDisplay(tester);
      await tester.pumpWidget(screen());
      final loc = _loc(tester);

      // No share plugin under test: the share attempt fails and says so.
      await tester.runAsync(() async {
        await tester.tap(_cta(loc.appInitErrorShareLogsButton));
        await _until(
          () => find
              .textContaining(loc.errorSharingLogsMessage(''))
              .evaluate()
              .isNotEmpty,
          pump: tester.pump,
        );
      });
      await tester.pumpAndSettle();
      expect(
        find.textContaining(loc.errorSharingLogsMessage('')),
        findsOneWidget,
      );
    });

    testWidgets('exporting logs reports a failed export', (tester) async {
      _setDisplay(tester);
      await tester.pumpWidget(screen());
      final loc = _loc(tester);
      await tester.tap(_cta(loc.appInitErrorMoreOptionsButton));
      await tester.pumpAndSettle();

      // No file picker plugin under test: the export fails and says so.
      await tester.runAsync(() async {
        await tester.tap(find.text(loc.appInitErrorExportLogsButton));
        await _until(
          () => find.text(loc.logsExportFailedMessage).evaluate().isNotEmpty,
          pump: tester.pump,
        );
      });
      await tester.pumpAndSettle();
      expect(find.text(loc.logsExportFailedMessage), findsOneWidget);
    });
  });

  group('InventoryUnreadableView', () {
    Future<StartupLocalizations> pump(
      WidgetTester tester, {
      VoidCallback? onRetry,
      VoidCallback? onQuit,
    }) async {
      await tester.pumpWidget(
        BullSupportScope(
          onContactSupport: (_, {message}) {},
          child: InventoryUnreadableView(
            onRetry: onRetry ?? () {},
            onQuit: onQuit ?? () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      return _loc(tester);
    }

    testWidgets('offers only retry, support and quit, each by name', (
      tester,
    ) async {
      _setDisplay(tester);
      final handle = tester.ensureSemantics();
      var retried = 0;
      var quit = 0;
      final loc = await pump(
        tester,
        onRetry: () => retried++,
        onQuit: () => quit++,
      );

      expect(find.text(loc.inventoryUnreadableTitle), findsOneWidget);
      final explanation = find.text(loc.inventoryUnreadableExplanation);
      final nextSteps = find.text(loc.inventoryUnreadableNextSteps);
      expect(explanation, findsOneWidget);
      expect(nextSteps, findsOneWidget);
      expect(
        tester.getTopLeft(nextSteps).dy,
        greaterThan(tester.getBottomLeft(explanation).dy),
      );
      expect(find.byType(BullIconBox), findsOneWidget);
      expect(tester.getSize(find.byType(BullIconBox)), const Size(52, 52));
      expect(find.byType(BullTopBar), findsNothing);
      expect(find.bySemanticsLabel(loc.inventoryUnreadableTitle), findsWidgets);
      // Retry, support and quit: no reset, delete, reinstall or recover action.
      expect(
        tester
            .widgetList<BullButton>(find.byType(BullButton))
            .map((button) => button.label),
        [
          loc.retry,
          loc.appInitErrorContactSupportButton,
          loc.inventoryUnreadableQuitButton,
        ],
      );
      expect(_primaryActions(tester), [loc.retry]);
      await tester.tap(_cta(loc.retry));
      await tester.tap(_cta(loc.inventoryUnreadableQuitButton));
      expect(retried, 1);
      expect(quit, 1);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('retry runs once however often it is pressed', (tester) async {
      _setDisplay(tester);
      var retried = 0;
      final loc = await pump(tester, onRetry: () => retried++);

      final retry = _cta(loc.retry);
      expect(tester.widget<BullButton>(retry).disabled, isFalse);
      final position = tester.getCenter(retry);
      await tester.tapAt(position);
      await tester.pump();
      expect(retried, 1);
      expect(tester.widget<BullButton>(retry).disabled, isTrue);
      await tester.tapAt(position);
      await tester.pump();
      expect(retried, 1);
    });

    test('is translated beyond English', () async {
      final fr = await StartupLocalizations.delegate.load(const Locale('fr'));
      final en = await StartupLocalizations.delegate.load(const Locale('en'));
      expect(fr.inventoryUnreadableQuitButton, 'Quitter');
      expect(
        fr.inventoryUnreadableExplanation,
        isNot(en.inventoryUnreadableExplanation),
      );
      expect(
        fr.inventoryUnreadableNextSteps,
        isNot(en.inventoryUnreadableNextSteps),
      );
    });
  });
}

/// Labels of the kit buttons on screen, in order.
List<String> _actions(WidgetTester tester) => [
  for (final button in tester.widgetList<BullButton>(find.byType(BullButton)))
    button.label,
];

/// The kit button whose (semantic) label is [label].
Finder _cta(String label) => find.byWidgetPredicate(
  (widget) => widget is BullButton && widget.label == label,
);

StartupLocalizations _loc(WidgetTester tester) =>
    StartupLocalizations.of(tester.element(find.byType(BullPageShell)));

/// Labels of the filled primary-coloured buttons on screen.
List<String> _primaryActions(WidgetTester tester) {
  final primary = tester.element(find.byType(BullPageShell)).bull.primary;
  return [
    for (final button in tester.widgetList<BullButton>(find.byType(BullButton)))
      if (tester
          .widgetList<Container>(
            find.descendant(
              of: find.byWidget(button),
              matching: find.byType(Container),
            ),
          )
          .any(
            (container) =>
                container.decoration is BoxDecoration &&
                (container.decoration! as BoxDecoration).color == primary,
          ))
        button.label,
  ];
}

Future<void> _until(
  bool Function() done, {
  Future<void> Function()? pump,
}) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await pump?.call();
  }
  expect(done(), isTrue);
}

void _setDisplay(WidgetTester tester) {
  tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
