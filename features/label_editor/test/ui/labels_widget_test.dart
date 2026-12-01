import 'dart:async';

import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullIcons, BullLabelChip;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_editor/label_editor.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Label label(String text) => Label.tx(id: 1, transactionId: 'tx', label: text);

  testWidgets('a long label is shortened to the limit', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        LabelsWidget(
          labels: [label('83c21ec56e5fa425fdf6319ad4f87ec5')],
          maxCharacters: 12,
        ),
      ),
    );
    expect(find.text('83c21ec56e5f…'), findsOneWidget);
  });

  testWidgets('a label within the limit is shown whole', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(LabelsWidget(labels: [label('Coffee')], maxCharacters: 12)),
    );
    expect(find.text('Coffee'), findsOneWidget);
  });

  testWidgets('without a limit the label is shown whole', (tester) async {
    const text = '83c21ec56e5fa425fdf6319ad4f87ec5';
    await tester.pumpWidget(wrapWithTheme(LabelsWidget(labels: [label(text)])));
    expect(find.text(text), findsOneWidget);
  });

  testWidgets('a note is deletable through a named 48 dp target', (
    tester,
  ) async {
    final deleted = <Label>[];
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrapWithTheme(
          LabelsWidget(
            labels: [label('Coffee')],
            onDelete: (l) async => deleted.add(l),
          ),
        ),
      );

      expect(find.byType(BullLabelChip), findsOneWidget);
      expect(tester, meetsGuideline(androidTapTargetGuideline));
      expect(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.bySemanticsLabel('Delete'));
      await tester.pump();
      expect(deleted.single.label, 'Coffee');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a shortened label shows its full text on long press', (
    tester,
  ) async {
    const text = '83c21ec56e5fa425fdf6319ad4f87ec5';
    await tester.pumpWidget(
      wrapWithTheme(LabelsWidget(labels: [label(text)], maxCharacters: 12)),
    );

    await tester.longPress(find.text('83c21ec56e5f…'));
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
  });

  testWidgets('a note being deleted shows progress until it finishes', (
    tester,
  ) async {
    final pending = Completer<void>();
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrapWithTheme(
          LabelsWidget(
            labels: [label('Coffee')],
            onDelete: (_) => pending.future,
          ),
        ),
      );

      await tester.tap(find.bySemanticsLabel('Delete'));
      await tester.pump();
      expect(find.byType(BullFadingLinearProgress), findsOneWidget);

      pending.complete();
      await tester.pumpAndSettle();
      expect(find.byType(BullFadingLinearProgress), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a system label is translated and never deletable', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          LabelEditorLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: LabelEditorLocalizations.supportedLocales,
        home: Scaffold(
          body: LabelsWidget(
            labels: [label(LabelSystem.selfSpend.label)],
            onDelete: (_) async {},
          ),
        ),
      ),
    );

    expect(find.text('Self Spend'), findsOneWidget);
    expect(find.byIcon(BullIcons.close), findsNothing);
  });
}
