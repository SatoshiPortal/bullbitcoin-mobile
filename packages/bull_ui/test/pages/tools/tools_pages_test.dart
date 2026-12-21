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
        Bip85Page(
          onBack: () {},
          onDeriveMnemonic: () => actions.add('mnemonic'),
          onDeriveHex: () => actions.add('hex'),
          loading: false,
          derivationCount: 0,
          derivationBuilder: (_, _) => const SizedBox.shrink(),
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
      FeeSourcePage(
        onBack: () {},
        busy: false,
        failure: null,
        options: [
          (option: FeeSourceOption.electrum, selected: true, onTap: null),
          (
            option: FeeSourceOption.mempool,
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
        hint: 'Fee estimate from your Electrum server.',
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
      LabelsPage page({bool loading = false}) => LabelsPage(
        onBack: () {},
        onImport: () => actions.add('import'),
        onExport: () => actions.add('export'),
        loading: loading,
      );
      final import = find.bySemanticsLabel(RegExp('^Import labels'));
      final export = find.bySemanticsLabel(RegExp('^Export labels'));
      await pump(tester, page());
      expect(
        tester.getSemantics(import),
        isSemantics(isButton: true, isEnabled: true, isFocusable: true),
      );
      await tester.tap(import);
      await tester.tap(export);
      expect(actions, ['import', 'export']);
      await checkTargets(tester);
      await pump(tester, page(loading: true));
      actions.clear();
      expect(tester.getSemantics(import), isSemantics(isEnabled: false));
      expect(tester.getSemantics(export), isSemantics(isEnabled: false));
      await tester.tap(find.text('Import labels'));
      await tester.tap(find.text('Export labels'));
      expect(actions, isEmpty);
    },
  );

  _semanticsTest('a blocking map failure replaces the list and offers retry', (
    tester,
  ) async {
    final actions = <String>[];
    await pump(
      tester,
      MerchantMapPage(
        onBack: () => actions.add('back'),
        map: const Text('Map surface'),
        syncing: false,
        merchantList: const Text('Places nearby'),
        failure: (
          message: 'Could not load places',
          onRetry: () => actions.add('retry'),
        ),
      ),
    );
    expect(find.text('Places nearby'), findsNothing);
    expect(find.text('Could not load places'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Retry'));
    await tester.tap(find.byTooltip('Back'));
    expect(actions, ['retry', 'back']);
    await checkTargets(tester);
  });

  testWidgets('syncing map shows the unified progress bar at the top edge', (
    tester,
  ) async {
    await pump(
      tester,
      MerchantMapPage(
        onBack: () {},
        map: const SizedBox.expand(),
        syncing: true,
        merchantList: const SizedBox.shrink(),
        failure: null,
        onFilter: () {},
      ),
    );
    final progress = find.byType(BullFadingLinearProgress);
    expect(progress, findsOneWidget);
    expect(tester.widget<BullFadingLinearProgress>(progress).trigger, isTrue);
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
        Scaffold(
          body: PriceChartContent(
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
            currencies: const [(value: 'CAD', label: 'CAD')],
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
      Scaffold(
        body: PriceChartContent(
          points: const [
            (price: 120000, label: '120,000.00', date: 'Dec 1'),
            (price: 130000, label: '130,000.00', date: 'Dec 2'),
          ],
          selectedIndex: null,
          semanticLabel: 'History points',
          currency: 'CAD',
          currencyFlag: '🇨🇦',
          currencyLabel: 'Fiat currency',
          currencies: const [(value: 'CAD', label: 'CAD')],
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
