import 'package:bip85_pages/bip85_pages.dart'
    show Bip85Localizations, Bip85Page;
import 'package:btc_map_pages/btc_map_pages.dart'
    show BtcMapLocalizations, MerchantMapPage;
import 'package:fees_pages/fees_pages.dart'
    show FeeSourceOption, FeeSourcePage, FeesLocalizations;
import 'package:label_editor_pages/label_editor_pages.dart'
    show LabelEditorLocalizations, LabelsPage;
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
        localizationsDelegates: const [
          Bip85Localizations.delegate,
          BtcMapLocalizations.delegate,
          FeesLocalizations.delegate,
          LabelEditorLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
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
}
