import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';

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
        onFilter: selected.add,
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
}
