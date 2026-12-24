import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show
        ArkVtxoFilterData,
        ArkVtxoRowData,
        ArkVtxoSummaryData,
        ArkVtxoTone,
        ArkVtxosCopy,
        ArkVtxosData,
        ArkVtxosFilterSheet,
        ArkVtxosPage;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Builder, Size;

import 'ark_test_app.dart';

void main() {
  testWidgets('VTXO inventory has named row actions and selected filters', (
    tester,
  ) async {
    final opened = <String>[];
    final selected = <int>[];
    await mountArk(
      tester,
      ArkVtxosPage(
        data: const ArkVtxosData(
          warning: null,
          emptyLabel: null,
          noneLabel: 'No VTXOs',
          filters: [
            ArkVtxoFilterData(index: 0, label: 'All (1)', selected: true),
            ArkVtxoFilterData(index: 1, label: 'Active (1)', selected: false),
          ],
          summary: ArkVtxoSummaryData(
            total: '125,000 sats',
            detail: 'Expires tomorrow',
          ),
          rows: [
            ArkVtxoRowData(
              id: 'atlas-vtxo',
              amount: '125,000 sats',
              status: 'Active',
              semantics: '125,000 sats, Active',
              tone: ArkVtxoTone.normal,
            ),
          ],
        ),
        copy: const ArkVtxosCopy(
          vtxosTotalInArk: 'Total in Ark',
          vtxosEmptyBody: 'No funds',
          vtxosBoardToArk: 'Board to Ark',
          vtxos: 'VTXOs',
          filterTooltip: 'Filter',
        ),
        details: null,
        onBack: () {},
        onBoard: null,
        onOpenFilters: () => selected.add(1),
        onOpen: opened.add,
      ),
    );
    expect(find.textContaining('Expires tomorrow'), findsOneWidget);
    expect(find.bySemanticsLabel('125,000 sats, Active'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('125,000 sats, Active'));
    await tester.tap(find.byTooltip('Filter'));
    expect(opened, ['atlas-vtxo']);
    expect(selected, [1]);
  });

  testWidgets('French filters stay accessible at 360dp', (tester) async {
    final semantics = tester.ensureSemantics();
    final selected = <int>[];
    const filters = [
      ArkVtxoFilterData(index: 0, label: 'Tous 20', selected: false),
      ArkVtxoFilterData(index: 1, label: 'Actifs 20', selected: false),
      ArkVtxoFilterData(index: 2, label: 'Bientôt expirés 12', selected: true),
      ArkVtxoFilterData(index: 3, label: 'Expirés 20', selected: false),
      ArkVtxoFilterData(index: 4, label: 'Verrouillés 20', selected: false),
    ];
    await mountArk(
      tester,
      Builder(
        builder: (context) => ArkVtxosPage(
          data: const ArkVtxosData(
            warning: null,
            emptyLabel: null,
            noneLabel: 'Aucun VTXO',
            filters: filters,
            summary: null,
            rows: [],
          ),
          copy: const ArkVtxosCopy(
            vtxosTotalInArk: 'Total dans Ark',
            vtxosEmptyBody: 'Aucun fonds',
            vtxosBoardToArk: 'Transférer vers Ark',
            vtxos: 'VTXO',
            filterTooltip: 'Filtrer',
          ),
          details: null,
          onBack: _inert,
          onBoard: null,
          onOpenFilters: () => ArkVtxosFilterSheet.show(
            context,
            title: 'Filtrer',
            filters: filters,
            onSelected: selected.add,
          ),
          onOpen: (_) {},
        ),
      ),
      locale: const Locale('fr'),
    );
    tester.view.physicalSize = const Size(360, 740);
    await tester.pump();
    await tester.tap(find.byTooltip('Filtrer'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(BullListGroup), findsOneWidget);
    expect(find.byType(BullSegmented), findsNothing);
    final option = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .singleWhere((node) => node.properties.label == 'Bientôt expirés 12');
    expect(option.properties.selected, isTrue);
    expect(option.properties.inMutuallyExclusiveGroup, isTrue);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(find.bySemanticsLabel('Bientôt expirés 12'));
    await tester.pumpAndSettle();
    expect(selected, [2]);
    semantics.dispose();
  });
}

void _inert() {}
