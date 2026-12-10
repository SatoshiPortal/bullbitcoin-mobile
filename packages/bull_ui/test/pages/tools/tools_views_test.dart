import 'dart:ui' show SemanticsAction;

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _semanticsTest(String description, WidgetTesterCallback run) {
  testWidgets(description, (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await run(tester);
    } finally {
      semantics.dispose();
    }
  });
}

void main() {
  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: bullUiLocalizationsDelegates,
        theme: ThemeData(extensions: testBullExtensions),
        home: page,
      ),
    );
  }

  Future<void> checkTargets(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  }

  _semanticsTest(
    'BIP85 delivers named derivation actions without derivation data',
    (tester) async {
      final actions = <String>[];
      await pump(
        tester,
        Bip85View(
          title: 'BIP85',
          warning: 'Back up your derivation paths.',
          mnemonicLabel: 'Next Mnemonic',
          hexLabel: 'Next HEX',
          onDeriveMnemonic: () => actions.add('mnemonic'),
          onDeriveHex: () => actions.add('hex'),
        ),
      );
      await tester.tap(find.bySemanticsLabel('Next Mnemonic'));
      await tester.tap(find.bySemanticsLabel('Next HEX'));
      expect(actions, ['mnemonic', 'hex']);
      await checkTargets(tester);
    },
  );

  _semanticsTest('the fee source exposes selection and disabled state', (
    tester,
  ) async {
    var selects = 0;
    await pump(
      tester,
      FeeSourceView(
        title: 'Bitcoin fee source',
        onBack: () {},
        busy: false,
        options: [
          (
            label: 'Electrum',
            description: 'Electrum server',
            icon: BullIcons.accountTree,
            selected: true,
            onTap: null,
          ),
          (
            label: 'Mempool',
            description: 'Mempool server',
            icon: BullIcons.showChart,
            selected: false,
            onTap: () => selects++,
          ),
        ],
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Electrum')),
      matchesSemantics(
        label: 'Electrum',
        hint: 'Electrum server',
        isButton: true,
        hasEnabledState: true,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    final mempool = find.bySemanticsLabel('Mempool');
    expect(
      tester.getSemantics(mempool),
      isSemantics(isButton: true, isEnabled: true, isFocusable: true),
    );
    await tester.tap(mempool);
    expect(selects, 1);
    await checkTargets(tester);
  });

  _semanticsTest(
    'labels reports import/export and disables both while loading',
    (tester) async {
      final actions = <String>[];
      LabelsView page({bool loading = false}) => LabelsView(
        title: 'BIP329 Labels',
        heading: 'Import/Export',
        description: 'Use the BIP329 format.',
        importLabel: 'Import Labels',
        exportLabel: 'Export Labels',
        onBack: () {},
        onImport: () => actions.add('import'),
        onExport: () => actions.add('export'),
        loading: loading,
      );
      await pump(tester, page());
      await tester.tap(find.bySemanticsLabel('Import Labels'));
      await tester.tap(find.bySemanticsLabel('Export Labels'));
      expect(actions, ['import', 'export']);
      await checkTargets(tester);
      await pump(tester, page(loading: true));
      for (final button in tester.widgetList<BullButton>(
        find.byType(BullButton),
      )) {
        expect(button.disabled, isTrue);
      }
    },
  );

  _semanticsTest('a blocking map failure replaces the list and offers retry', (
    tester,
  ) async {
    final actions = <String>[];
    await pump(
      tester,
      MerchantMapView(
        title: 'Map',
        onBack: () => actions.add('back'),
        map: const Text('Map surface'),
        syncing: false,
        merchantList: const Text('Places nearby'),
        blockingFailure: 'Could not load places',
        retryLabel: 'Retry',
        onRetry: () => actions.add('retry'),
      ),
    );
    expect(find.text('Places nearby'), findsNothing);
    expect(find.text('Could not load places'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.tap(find.byTooltip('Back'));
    expect(actions, ['retry', 'back']);
    await checkTargets(tester);
  });

  testWidgets('price painter compares samples by value, not identity', (
    tester,
  ) async {
    Future<CustomPainter> painterFor({
      double middlePrice = 120,
      int selectedIndex = 2,
      Color selection = Colors.black,
    }) async {
      await pump(
        tester,
        PriceHistoryView(
          title: 'Price history',
          onBack: () {},
          chart: PriceHistoryView.chartContent(
            points: [
              (price: 100, label: '100.00', date: 'Dec 1'),
              (price: middlePrice, label: 'Middle', date: 'Dec 2'),
              (price: 130, label: '130.00', date: 'Dec 3'),
            ],
            selectedIndex: selectedIndex,
            semanticLabel: 'History points',
            currency: 'CAD',
            currencyFlag: '🇨🇦',
            currencyLabel: 'Fiat currency',
            currencies: const [BullPickerItem(value: 'CAD', label: 'CAD')],
            foreground: Colors.black,
            selection: selection,
            onSelect: (_) {},
            onCurrencyChanged: (_) {},
          ),
        ),
      );
      final chart = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.size == Size.infinite,
      );
      final painter = tester.widget<CustomPaint>(chart).painter;
      if (painter == null) fail('Chart has no painter');
      return painter;
    }

    final original = await painterFor();
    final equivalent = await painterFor();
    expect(equivalent, isNot(same(original)));
    expect(equivalent.shouldRepaint(original), isFalse);
    expect(
      (await painterFor(middlePrice: 121)).shouldRepaint(original),
      isTrue,
    );
    expect(
      (await painterFor(selectedIndex: 1)).shouldRepaint(original),
      isTrue,
    );
    expect(
      (await painterFor(selection: Colors.blue)).shouldRepaint(original),
      isTrue,
    );
    await tester.pumpAndSettle();
  });

  _semanticsTest('price history chart exposes its points as a slider', (
    tester,
  ) async {
    final selected = <int>[];
    await pump(
      tester,
      PriceHistoryView(
        title: 'Price history',
        onBack: () {},
        chart: PriceHistoryView.chartContent(
          points: const [
            (price: 120000, label: '120,000.00', date: 'Dec 1'),
            (price: 130000, label: '130,000.00', date: 'Dec 2'),
          ],
          selectedIndex: null,
          semanticLabel: 'History points',
          currency: 'CAD',
          currencyFlag: '🇨🇦',
          currencyLabel: 'Fiat currency',
          currencies: const [BullPickerItem(value: 'CAD', label: 'CAD')],
          foreground: Colors.black,
          selection: Colors.black,
          onSelect: selected.add,
          onCurrencyChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('130,000.00'), findsOneWidget);
    expect(find.byTooltip('Fiat currency'), findsOneWidget);
    final slider = tester.getSemantics(find.bySemanticsLabel('History points'));
    final owner = slider.owner;
    if (owner == null) fail('Chart slider is not attached');
    owner.performAction(slider.id, SemanticsAction.decrease);
    await tester.pump();
    expect(selected, [0]);
    await checkTargets(tester);
  });
}
