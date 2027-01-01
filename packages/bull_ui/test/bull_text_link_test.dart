import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsAction;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _fullId =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

void main() {
  List<String> captureClipboard(WidgetTester tester) {
    final writes = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments case {'text': final String value}
          when call.method == 'Clipboard.setData') {
        writes.add(value);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return writes;
  }

  Future<void> dismissFeedback(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }

  Future<FontWeight?> weightOf(
    WidgetTester tester, {
    required bool bold,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: bullUiExtensions(
            colors: testBullTheme,
            brightness: Brightness.light,
          ),
        ),
        home: Scaffold(
          body: BullTextLink(text: 'Change', onTap: () {}, bold: bold),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(BullTextLink),
        matching: find.byType(RichText),
      ),
    );
    return paragraph.text.style?.fontWeight;
  }

  testWidgets('a bold link draws its text bold', (tester) async {
    expect(await weightOf(tester, bold: true), FontWeight.w700);
    expect(await weightOf(tester, bold: false), isNot(FontWeight.w700));
  });

  testWidgets('value text keeps the theme link color with custom typography', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: bullUiExtensions(
            colors: testBullTheme,
            brightness: Brightness.light,
          ),
        ),
        home: const Scaffold(
          body: BullValueLink(
            value: 'public address',
            semanticsLabel: 'Address',
            copyLabel: 'Copy',
            copiedMessage: 'Copied',
            textStyle: TextStyle(color: Colors.black, fontSize: 19),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(BullTextLink),
        matching: find.byType(RichText),
      ),
    );
    expect(paragraph.text.style?.color, testBullTheme.primaryText);
    expect(paragraph.text.style?.fontSize, 19);
  });

  testWidgets('an uppercase link draws capitals and keeps its spoken name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: bullUiExtensions(
            colors: testBullTheme,
            brightness: Brightness.light,
          ),
        ),
        home: Scaffold(
          body: BullTextLink(
            text: 'Technical details',
            onTap: () {},
            uppercase: true,
          ),
        ),
      ),
    );
    expect(find.text('TECHNICAL DETAILS'), findsOneWidget);
    expect(find.bySemanticsLabel('Technical details'), findsOneWidget);
    // Prototype `.link`: the small tracked label, not body text.
    final text = tester.widget<Text>(find.text('TECHNICAL DETAILS'));
    final label = tester.element(find.text('TECHNICAL DETAILS')).bullType;
    expect(text.style?.fontSize, label.sectionLabel.fontSize);
    expect(text.style?.letterSpacing, label.sectionLabel.letterSpacing);
    handle.dispose();
  });

  testWidgets(
    'long-press copies full copyValue with localized fallback snackbar while tap still fires onTap',
    (tester) async {
      final handle = tester.ensureSemantics();
      final writes = captureClipboard(tester);
      var taps = 0;
      final shortened = bullShortIdentifier(_fullId);

      await tester.pumpWidget(
        wrapWithTheme(
          Center(
            child: BullTextLink(
              text: shortened,
              semanticsLabel: 'Transaction ID: $shortened',
              copyValue: _fullId,
              onTap: () => taps++,
            ),
          ),
        ),
      );

      final link = find.byType(BullTextLink);
      final semantics = tester.getSemantics(link);
      expect(
        semantics,
        matchesSemantics(
          label: 'Transaction ID: $shortened',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          hasLongPressAction: true,
          hasFocusAction: true,
          isFocusable: true,
          onLongPressHint: 'Copy',
          customActions: const [CustomSemanticsAction(label: 'Copy')],
        ),
      );
      final data = semantics.getSemanticsData();
      expect(data.label, isNot(contains(_fullId)));
      expect(data.hint, isNot(contains(_fullId)));

      await tester.longPress(link);
      await tester.pump();
      expect(writes, [_fullId]);
      expect(taps, 0);
      expect(find.text('Copied to clipboard'), findsOneWidget);
      await dismissFeedback(tester);

      final copyActionId = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Copy'),
      );
      tester.semantics.performAction(
        find.semantics.byLabel('Transaction ID: $shortened'),
        SemanticsAction.customAction,
        args: copyActionId,
      );
      await tester.pump();
      expect(writes, [_fullId, _fullId]);
      expect(taps, 0);
      await dismissFeedback(tester);

      await tester.tap(link);
      await tester.pump();
      expect(taps, 1);
      expect(writes, [_fullId, _fullId]);

      handle.dispose();
    },
  );

  testWidgets('copyValue uses custom copiedMessage and onLongPressHint', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final writes = captureClipboard(tester);

    await tester.pumpWidget(
      wrapWithTheme(
        Center(
          child: BullTextLink(
            text: '0123456…9abcdef',
            copyValue: _fullId,
            copiedMessage: 'Copied identifier',
            onLongPressHint: 'Copy identifier',
            onTap: () {},
          ),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(BullTextLink)),
      isSemantics(
        hasLongPressAction: true,
        onLongPressHint: 'Copy identifier',
        customActions: const [CustomSemanticsAction(label: 'Copy identifier')],
      ),
    );

    await tester.longPress(find.byType(BullTextLink));
    await tester.pump();
    expect(writes, [_fullId]);
    expect(find.text('Copied identifier'), findsOneWidget);
    await dismissFeedback(tester);

    handle.dispose();
  });

  testWidgets('empty copyValue does not expose long-press copy', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final writes = captureClipboard(tester);

    await tester.pumpWidget(
      wrapWithTheme(
        Center(
          child: BullTextLink(text: 'Details', copyValue: '', onTap: () {}),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(BullTextLink)),
      matchesSemantics(
        label: 'Details',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );

    await tester.longPress(find.byType(BullTextLink));
    await tester.pump();
    expect(writes, isEmpty);

    handle.dispose();
  });

  testWidgets('custom onLongPress overrides copyValue', (tester) async {
    final handle = tester.ensureSemantics();
    final writes = captureClipboard(tester);
    var longPresses = 0;

    await tester.pumpWidget(
      wrapWithTheme(
        Center(
          child: BullTextLink(
            text: '0123456…9abcdef',
            copyValue: _fullId,
            onLongPressHint: 'Inspect raw value',
            onLongPress: () => longPresses++,
            onTap: () {},
          ),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(BullTextLink)),
      isSemantics(
        hasLongPressAction: true,
        onLongPressHint: 'Inspect raw value',
        customActions: const [
          CustomSemanticsAction(label: 'Inspect raw value'),
        ],
      ),
    );

    await tester.longPress(find.byType(BullTextLink));
    await tester.pump();
    expect(longPresses, 1);
    expect(writes, isEmpty);

    handle.dispose();
  });
}
