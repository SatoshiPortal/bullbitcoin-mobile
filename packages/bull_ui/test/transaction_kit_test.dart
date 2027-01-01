import 'dart:io';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

const _id =
    '0123456789abcdef0123456789abcdef'
    'abcdef0123456789abcdef0123456789';

void main() {
  test('formats signs and truncates only beyond fifteen characters', () {
    expect(bullSignedAmount('12', BullAmountSign.credit), '+12');
    expect(bullSignedAmount('12', BullAmountSign.debit), '−12');
    expect(bullSignedAmount('0', BullAmountSign.none), '0');
    expect(bullShortIdentifier('123456789012345'), '123456789012345');
    expect(bullShortIdentifier('1234567890123456'), '1234567…0123456');
  });

  testWidgets('identifier truncation preserves graphemes and copies original', (
    tester,
  ) async {
    final clipboard = _clipboard(tester);
    const value = '123456💸78901234e\u0301';
    final text = bullShortIdentifier(value);
    expect(text, '123456💸…901234e\u0301');
    await tester.pumpWidget(
      wrapWithTheme(
        const BullCopyValue(
          value: value,
          copyLabel: 'Copy',
          copiedMessage: 'Copied',
        ),
      ),
    );
    await tester.longPress(find.byType(BullCopyValue));
    expect(clipboard, [value]);
    await _dismissFeedback(tester);
  });

  testWidgets('amount hero uses themed captions and exposes the unit action', (
    tester,
  ) async {
    var toggles = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullAmountHero(
          amount: '12,000',
          unit: 'sats',
          sign: BullAmountSign.debit,
          fiat: r'$12.00',
          status: 'Waiting',
          statusTone: BullStatusTone.warning,
          unitTooltip: 'Change amount unit',
          onUnitTap: () => toggles++,
        ),
      ),
    );
    expect(find.text('−12,000'), findsOneWidget);
    final caption = tester.widget<Text>(find.text(r'$12.00 · Waiting'));
    final parts = (caption.textSpan as TextSpan).children;
    expect(parts?.last.style?.color, testBullTheme.warning);
    expect(
      tester
          .getSemantics(find.byTooltip('Change amount unit'))
          .getSemanticsData()
          .label,
      contains('sats'),
    );
    await _guidelines(tester);
    await tester.tap(find.byTooltip('Change amount unit'));
    expect(toggles, 1);
  });

  testWidgets('text links use the kit link color and expose a named button', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        Center(
          child: BullTextLink(
            text: 'Waiting',
            semanticsLabel: 'Open validation status',
            onTap: () => taps++,
          ),
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('Waiting'));
    expect(text.style?.color, testBullTheme.primaryText);
    expect(text.style?.decoration, isNot(TextDecoration.underline));
    final render = tester.renderObject<RenderBox>(find.text('Waiting'));
    final baseline = render.getDryBaseline(
      render.constraints,
      TextBaseline.alphabetic,
    );
    expect(baseline, isNotNull);
    final painter = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(BullTextLink),
            matching: find.byWidgetPredicate(
              (widget) => widget is CustomPaint && widget.child is Text,
            ),
          ),
        )
        .foregroundPainter;
    expect(painter, isNotNull);
    if (baseline case final y?) {
      expect(
        (Canvas canvas) => painter?.paint(canvas, render.size),
        paints..line(
          p1: Offset(0, y + 4),
          color: testBullTheme.primaryText,
          strokeWidth: 1,
        ),
      );
    }
    expect(
      tester.getSemantics(find.bySemanticsLabel('Open validation status')),
      matchesSemantics(
        label: 'Open validation status',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );
    await _guidelines(tester);
    await tester.tap(find.text('Waiting'));
    expect(taps, 1);
  });

  testWidgets('copy value writes the full payload and announces feedback', (
    tester,
  ) async {
    final writes = _clipboard(tester);
    await tester.pumpWidget(
      wrapWithTheme(
        const Center(
          child: BullCopyValue(
            value: _id,
            copyLabel: 'Copy',
            copiedMessage: 'Copied to clipboard',
          ),
        ),
      ),
    );
    final display = find.descendant(
      of: find.byType(BullCopyValue),
      matching: find.byType(Text),
    );
    expect(
      tester.widget<Text>(display).style?.color,
      testBullTheme.primaryText,
    );
    await tester.longPress(display);
    await tester.pump();
    expect(writes, [_id]);
    expect(find.text('Copied to clipboard'), findsOneWidget);
    await _dismissFeedback(tester);
  });

  testWidgets('action stack uses uniform dimensions, order and roles', (
    tester,
  ) async {
    var triggered = '';
    Widget actions() => BullActionStack(
      primary: BullStackAction(
        label: 'Copy',
        onPressed: () => triggered = 'copy',
      ),
      secondary: [
        BullStackAction(
          label: 'View in explorer',
          onPressed: () => triggered = 'explorer',
        ),
        const BullStackAction(label: 'Share', onPressed: null),
      ],
    );
    await tester.pumpWidget(wrapWithTheme(actions()));
    final buttons = find.byType(BullButton);
    final primary = tester.getRect(buttons.first);
    expect(primary.height, 54);
    expect(tester.widget<BullButton>(buttons.first).outlined, isFalse);
    for (var i = 1; i < 3; i++) {
      expect(tester.widget<BullButton>(buttons.at(i)).outlined, isTrue);
      expect(tester.getRect(buttons.at(i)).size, primary.size);
      expect(tester.getRect(buttons.at(i)).top, greaterThan(primary.bottom));
    }
    expect(find.text('VIEW IN EXPLORER'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('View in explorer'));
    expect(triggered, 'explorer');
    await tester.tap(find.text('SHARE'), warnIfMissed: false);
    expect(triggered, 'explorer');
    await _guidelines(tester);

    await tester.pumpWidget(
      wrapWithTheme(
        Center(
          child: SizedBox(
            width: 130,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: actions(),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(buttons.first).height, greaterThan(54));
    expect(tester.getSize(buttons.at(1)), tester.getSize(buttons.first));
  });

  testWidgets('fee sheet shows a fiat detail under the lines that carry one', (
    tester,
  ) async {
    await _openSheet(
      tester,
      const BullFeeSheet(
        title: 'Fee details',
        rows: [
          BullFeeLine(
            label: 'Swap fee (0.25%)',
            value: '−250 sats',
            detail: '0.25 CAD',
          ),
          BullFeeLine(label: 'Network fee', value: '−12 sats'),
        ],
        total: BullFeeLine(
          label: 'Total',
          value: '−262 sats',
          detail: '0.26 CAD',
        ),
        explanation: '',
      ),
    );
    expect(find.text('Swap fee (0.25%)'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('0.25 CAD')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('−250 sats')).dy),
    );
    expect(
      tester.getTopRight(find.text('0.25 CAD')).dx,
      tester.getTopRight(find.text('−250 sats')).dx,
    );
    expect(
      tester.getTopLeft(find.text('0.26 CAD')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('−262 sats')).dy),
    );
    expect(
      tester.widget<Text>(find.text('−262 sats')).style?.fontWeight,
      FontWeight.w700,
    );
    expect(find.textContaining('CAD'), findsNWidgets(2));
  });

  testWidgets('fee sheet renders signed items, bold total and explanation', (
    tester,
  ) async {
    await _openSheet(
      tester,
      const BullFeeSheet(
        title: 'Fee details',
        rows: [BullFeeLine(label: 'Network fee', value: '−12 sats')],
        total: BullFeeLine(label: 'Total', value: '+500 sats'),
        explanation: 'Fees are deducted from the invoice amount.',
        afterTotal: [BullFeeLine(label: 'Received', value: '+488 sats')],
      ),
    );
    expect(find.text('−12 sats'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Received')).dy,
      greaterThan(tester.getBottomLeft(find.text('Total')).dy),
    );
    expect(
      tester.getTopLeft(find.text('+488 sats')).dy,
      lessThan(
        tester
            .getTopLeft(find.text('Fees are deducted from the invoice amount.'))
            .dy,
      ),
    );
    expect(
      find.text('Fees are deducted from the invoice amount.'),
      findsOneWidget,
    );
    for (final text in ['Total', '+500 sats']) {
      expect(
        tester.widget<Text>(find.text(text)).style?.fontWeight,
        FontWeight.w700,
      );
    }
  });

  testWidgets(
    'fee sheet keeps the original quote label on one line at 402 dp',
    (tester) async {
      final font = [
        File('../../assets/fonts/GolosText.ttf'),
        File('assets/fonts/GolosText.ttf'),
      ].firstWhere((file) => file.existsSync());
      await tester.runAsync(
        () =>
            (FontLoader('Golos Text')..addFont(
                  Future.value(ByteData.sublistView(font.readAsBytesSync())),
                ))
                .load(),
      );
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _openSheet(
        tester,
        const BullFeeSheet(
          title: 'Fee details',
          rows: [
            BullFeeLine(
              label: 'Original destination quote',
              value: '99,464 sats',
            ),
          ],
          total: BullFeeLine(label: 'Total fees', value: '−760 sats'),
          explanation: '',
        ),
      );
      final quote = tester.getSize(find.text('Original destination quote'));
      final total = tester.getSize(find.text('Total fees'));
      expect(quote.height, total.height);
    },
  );

  testWidgets('the Status hero uses compact amount and unit roles', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullAmountHero(
          amount: '825',
          sign: BullAmountSign.credit,
          unit: 'sats',
          compact: true,
        ),
      ),
    );
    expect(tester.widget<Text>(find.text('+825')).style?.fontSize, 44);
    expect(tester.widget<Text>(find.text('sats')).style?.fontSize, 22);
  });

  testWidgets('note row shows at most two lines, copies all text and deletes', (
    tester,
  ) async {
    final writes = _clipboard(tester);
    const note = 'An invoice note\nwith a second line\nand a third line.';
    var deletes = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullNoteRow(
          note: note,
          copyLabel: 'Copy note',
          deleteLabel: 'Delete invoice note',
          onDelete: () => deletes++,
          copiedMessage: 'Copied to clipboard',
        ),
      ),
    );
    final noteText = find.text(note);
    expect(tester.widget<Text>(noteText).maxLines, 2);
    expect(tester.widget<Text>(noteText).textAlign, TextAlign.end);
    expect(tester.getSize(find.byType(BullNoteRow)).height, 48);
    await _guidelines(tester);
    await tester.longPress(noteText);
    await tester.pump();
    expect(writes, [note]);
    await _dismissFeedback(tester);
    final copyAction = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Copy note'),
    );
    final noteNode = find.semantics.byLabel(note);
    tester.semantics.performAction(
      noteNode,
      SemanticsAction.customAction,
      args: copyAction,
    );
    await tester.pump();
    expect(writes, [note, note]);
    await _dismissFeedback(tester);
    await tester.tap(find.byTooltip('Delete invoice note'));
    expect(deletes, 1);
  });

  testWidgets('tinted warning and error use theme containers', (tester) async {
    for (final (tone, wash) in [
      (BullNoticeTone.warning, testBullTheme.warningContainer),
      (BullNoticeTone.error, testBullTheme.errorContainer),
    ]) {
      await tester.pumpWidget(
        wrapWithTheme(
          BullNotice(body: 'Payment warning', tone: tone, tinted: true),
        ),
      );
      final decorations = tester.widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(BullNotice),
          matching: find.byType(DecoratedBox),
        ),
      );
      final fill = decorations
          .map((box) => box.decoration)
          .whereType<BoxDecoration>();
      expect(fill.any((box) => box.color == wash), isTrue);
    }
  });

  testWidgets('loading skeletons announce one inert state and pin controls', (
    tester,
  ) async {
    for (final (child, buttonCount, lineCount) in [
      (const BullDetailsSkeleton(loadingLabel: 'Loading', rowCount: 8), 2, 17),
      (const BullStatusSkeleton(loadingLabel: 'Loading', stepCount: 3), 1, 6),
    ]) {
      await tester.pumpWidget(
        wrapWithTheme(
          Align(
            alignment: Alignment.topCenter,
            child: SizedBox(height: 300, width: 320, child: child),
          ),
        ),
      );
      final boxes = find.byType(BullShimmerBox);
      expect(boxes, findsNWidgets(buttonCount + 1));
      expect(find.byType(BullShimmerLine), findsNWidgets(lineCount));
      expect(find.byType(BullButton), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Loading')),
        matchesSemantics(label: 'Loading', isLiveRegion: true),
      );
      final footer = tester.getRect(boxes.last);
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -165),
      );
      await tester.pump();
      expect(tester.getRect(boxes.last), footer);
    }
  });
}

Future<void> _openSheet(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    wrapWithTheme(
      Builder(
        builder: (context) => BullButton.primary(
          label: 'Open',
          onPressed: () =>
              BullBottomSheet.show<void>(context: context, child: child),
        ),
      ),
    ),
  );
  await tester.tap(find.text('OPEN'));
  await tester.pumpAndSettle();
}

List<String> _clipboard(WidgetTester tester) {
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

Future<void> _guidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

Future<void> _dismissFeedback(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}
