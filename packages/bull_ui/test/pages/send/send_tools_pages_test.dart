import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in AppThemeType.values) {
    testWidgets('broadcast input actions work in $theme', (tester) async {
      var cameras = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(theme),
          localizationsDelegates: bullUiLocalizationsDelegates,
          home: BroadcastSignedTxPage(
            title: 'Broadcast signed transaction',
            pasteHint: 'Paste a PSBT or transaction HEX',
            cameraLabel: 'Camera',
            nfcLabel: 'NFC',
            pushTxLabel: 'PushTx',
            broadcastLabel: 'Broadcast',
            doneLabel: 'Done',
            onBack: () {},
            onPaste: (_) {},
            onCamera: () => cameras++,
            onNfc: null,
            onScanPushTx: () {},
            onDone: () {},
          ),
        ),
      );
      expect(find.text('Paste a PSBT or transaction HEX'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Camera')).dy,
        lessThan(tester.getTopLeft(find.text('NFC')).dy),
      );
      expect(
        tester.getTopLeft(find.text('NFC')).dy,
        lessThan(tester.getTopLeft(find.text('PushTx')).dy),
      );
      await tester.tap(find.text('Camera'));
      expect(cameras, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('broadcast input fits large text in $theme', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(theme),
          localizationsDelegates: bullUiLocalizationsDelegates,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: BroadcastSignedTxPage(
              title: 'Broadcast signed transaction',
              pasteHint: 'Paste a PSBT or transaction HEX',
              cameraLabel: 'Camera',
              nfcLabel: 'NFC',
              pushTxLabel: 'PushTx',
              broadcastLabel: 'Broadcast',
              doneLabel: 'Done',
              onBack: () {},
              onPaste: (_) {},
              onCamera: () {},
              onNfc: () {},
              onScanPushTx: () {},
              onDone: () {},
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  const copy = (
    title: 'Consolidate',
    description: 'Combine wallet outputs.',
    unavailable: 'Wallet unavailable',
    failedTitle: 'Consolidation failed',
    failedBody: 'Please try again.',
    outputs: 'Outputs',
    amount: 'Amount',
    networkFees: 'Network fees',
    transactions: 'Transactions',
    inProgress: 'Consolidating…',
    successTitle: 'Consolidation started',
    successBody: 'Waiting for confirmation.',
    done: 'Done',
  );

  for (final theme in AppThemeType.values) {
    testWidgets('consolidation review order and large text in $theme', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(theme),
          localizationsDelegates: bullUiLocalizationsDelegates,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: ConsolidationPage(
              copy: copy,
              status: ConsolidationPageStatus.review,
              review: const (
                amount: '612 000 sats',
                fee: '960 sats',
                outputs: 48,
                transactions: 2,
              ),
              onBack: () {},
              onSubmit: () {},
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Consolidate'), findsWidgets);
      expect(find.text('Outputs'), findsOneWidget);
      expect(find.text('Network fees'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Outputs')).dy,
        lessThan(tester.getTopLeft(find.text('Network fees')).dy),
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('broadcast pins named input and review actions', (tester) async {
    final semantics = tester.ensureSemantics();
    var cameras = 0;
    Widget page({Widget? review, VoidCallback? broadcast}) =>
        BroadcastSignedTxPage(
          title: 'Broadcast signed transaction',
          pasteHint: 'Paste a PSBT or transaction HEX',
          cameraLabel: 'Camera',
          nfcLabel: 'NFC',
          pushTxLabel: 'PushTx',
          broadcastLabel: 'Broadcast',
          doneLabel: 'Done',
          onBack: () {},
          onPaste: (_) {},
          onCamera: () => cameras++,
          onNfc: () {},
          onScanPushTx: () {},
          onDone: () {},
          review: review,
          onBroadcast: broadcast,
          error: review == null ? null : 'Broadcast failed',
        );

    await tester.pumpWidget(wrapWithTheme(page()));
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Broadcast signed transaction'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Paste'), findsOneWidget);
    expect(find.text('Paste a PSBT or transaction HEX'), findsOneWidget);
    expect(find.bySemanticsLabel('PushTx'), findsOneWidget);
    expect(find.bySemanticsLabel('NFC'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Camera'));
    expect(cameras, 1);
    await _expectAccessible(tester);

    const review = Text('Transaction review');
    await tester.pumpWidget(wrapWithTheme(page(review: review)));
    expect(find.bySemanticsLabel('Camera'), findsNothing);
    expect(find.text('Transaction review'), findsOneWidget);
    expect(find.text('Broadcast failed'), findsOneWidget);
    _expectEnabled(tester, 'Broadcast', false);
    await tester.pumpWidget(
      wrapWithTheme(page(review: review, broadcast: () {})),
    );
    _expectEnabled(tester, 'Broadcast', true);
    await _expectAccessible(tester);
    semantics.dispose();
  });

  testWidgets('NFC scanner exposes its heading, scanner and back control', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var backs = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BroadcastScanNfcPage(
          title: 'NFC',
          onBack: () => backs++,
          scanner: const Center(child: Text('Waiting for an NFC tag')),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('NFC')),
      matchesSemantics(label: 'NFC', isHeader: true),
    );
    expect(find.text('Waiting for an NFC tag'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
    await _expectAccessible(tester);
    semantics.dispose();
  });

  testWidgets('QR scanner exposes a named close action and progress', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var closes = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BroadcastScanQrPage(
          scanner: const Center(child: Text('Camera preview')),
          closeIcon: Icons.cancel_outlined,
          closeLabel: 'Close scanner',
          onClose: () => closes++,
          progress: '2 / 5',
        ),
      ),
    );
    expect(find.text('Camera preview'), findsOneWidget);
    expect(find.text('2 / 5'), findsOneWidget);
    await tester.tap(find.byTooltip('Close scanner'));
    expect(closes, 1);
    await _expectAccessible(tester);
    semantics.dispose();
  });

  testWidgets('consolidation distinguishes review, progress and success', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var submits = 0;
    var backs = 0;
    Widget page(ConsolidationPageStatus status, {VoidCallback? submit}) =>
        ConsolidationPage(
          copy: copy,
          status: status,
          onBack: () => backs++,
          review: const (
            amount: '612 000 sats',
            fee: '960 sats',
            outputs: 48,
            transactions: 2,
          ),
          onSubmit: submit,
        );

    await tester.pumpWidget(
      wrapWithTheme(page(ConsolidationPageStatus.review)),
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Outputs'), findsOneWidget);
    expect(find.text('48'), findsOneWidget);
    expect(find.text('960 sats'), findsOneWidget);
    final submit = find.ancestor(
      of: find.text('Consolidate'),
      matching: find.byType(BullButton),
    );
    expect(tester.widget<BullButton>(submit).disabled, isTrue);

    await tester.pumpWidget(
      wrapWithTheme(
        page(ConsolidationPageStatus.review, submit: () => submits++),
      ),
    );
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    expect(submits, 1);
    await _expectAccessible(tester);

    await tester.pumpWidget(
      wrapWithTheme(page(ConsolidationPageStatus.broadcasting)),
    );
    expect(find.text('Consolidating…'), findsOneWidget);
    expect(submit, findsNothing);

    await tester.pumpWidget(
      wrapWithTheme(page(ConsolidationPageStatus.success)),
    );
    expect(find.text('Consolidation started'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Done'));
    expect(backs, 1);
    await _expectAccessible(tester);
    semantics.dispose();
  });

  testWidgets('fee replacement exposes back and the selected fee option', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var backs = 0;
    var fastest = 0;
    Widget page({required bool selected, VoidCallback? broadcast}) =>
        ReplaceByFeePage(
          title: 'Replace-by-fee',
          doneLabel: 'Done',
          backLabel: 'Back to transaction',
          originalTitle: 'Original transaction',
          originalRate: 'Fee Rate: 2.0 sat/vbyte',
          broadcastLabel: 'Broadcast',
          onBack: () => backs++,
          loading: false,
          options: (
            fastestTitle: 'Fastest',
            fastestDescription: 'Estimated delivery ~ 10 minutes',
            fastestRate: 'Fee Rate: 8.5 sat/vbyte',
            fastestSelected: selected,
            onSelectFastest: () => fastest++,
            customFee: (
              title: 'Custom fee',
              hint: 'Enter relative fee in sats/vB',
              suffix: 'sat/vB',
              initialValue: '3',
              selected: !selected,
              focusNode: null,
              previewRateFor: (input) => '${double.parse(input)} sat/vB',
              warningFor: (_) => null,
              onChanged: (_) {},
            ),
          ),
          onBroadcast: broadcast,
        );

    await tester.pumpWidget(wrapWithTheme(page(selected: false)));
    expect(find.text('Replace-by-fee'), findsOneWidget);
    expect(find.text('Fee Rate: 2.0 sat/vbyte'), findsOneWidget);
    expect(find.text('Custom fee'), findsOneWidget);
    final title = find.text('Custom fee');
    final rate = find.text('3.0 sat/vB');
    final field = find.byType(TextField);
    expect(rate, findsOneWidget);
    expect(tester.getTopLeft(rate).dy - tester.getBottomLeft(title).dy, 2);
    expect(tester.getTopLeft(field).dy - tester.getBottomLeft(rate).dy, 8);
    _expectEnabled(tester, 'Broadcast', false);
    await tester.tap(find.text('Fastest'));
    expect(fastest, 1);
    await tester.pumpWidget(
      wrapWithTheme(page(selected: true, broadcast: () {})),
    );
    _expectEnabled(tester, 'Broadcast', true);
    final tile = find.bySemanticsLabel(RegExp('Fastest'));
    expect(
      tester.getSemantics(tile),
      matchesSemantics(
        label:
            'Fastest\nEstimated delivery ~ 10 minutes\nFee Rate: 8.5 sat/vbyte',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    await tester.tap(find.byTooltip('Back to transaction'));
    expect(backs, 1);
    await _expectAccessible(tester);
    semantics.dispose();
  });
}

void _expectEnabled(WidgetTester tester, String label, bool enabled) {
  expect(
    tester.getSemantics(find.bySemanticsLabel(label)),
    matchesSemantics(
      label: label,
      isButton: true,
      hasEnabledState: true,
      isEnabled: enabled,
      hasTapAction: enabled,
    ),
  );
}

Future<void> _expectAccessible(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
}
