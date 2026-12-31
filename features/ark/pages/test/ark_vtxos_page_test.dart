import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Builder, Semantics, Size;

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
        data: ArkVtxosData(
          hidden: false,
          warning: null,
          isEmpty: false,
          activeFilter: ArkVtxoFilterKind.all,
          filters: const [
            ArkVtxoFilterData(
              kind: ArkVtxoFilterKind.all,
              count: 1,
              selected: true,
            ),
            ArkVtxoFilterData(
              kind: ArkVtxoFilterKind.active,
              count: 1,
              selected: false,
            ),
          ],
          summary: ArkVtxoSummaryData(
            totalSats: BigInt.from(125000),
            liveCount: 1,
            nextExpiryBlocks: 144,
          ),
          rows: [
            ArkVtxoRowData(
              id: 'atlas-vtxo',
              sats: BigInt.from(125000),
              tone: ArkVtxoTone.normal,
              blocksLeft: 144,
              state: ArkVtxoStateKind.spendable,
            ),
          ],
        ),
        details: null,
        onBack: () {},
        onBoard: null,
        onOpenFilters: () => selected.add(1),
        onOpen: opened.add,
        onRefresh: () async {},
      ),
    );
    expect(find.text('1 VTXO'), findsOneWidget);
    expect(find.text('NEXT EXPIRY'), findsOneWidget);
    expect(find.text('~1 day'), findsOneWidget);
    expect(
      find.bySemanticsLabel('125,000 sats, Expires in ~1 day. Show details'),
      findsOneWidget,
    );
    await tester.tap(
      find.bySemanticsLabel('125,000 sats, Expires in ~1 day. Show details'),
    );
    await tester.tap(find.byTooltip('Filters'));
    expect(opened, ['atlas-vtxo']);
    expect(selected, [1]);
  });

  ArkVtxosPage unknownPage({bool hidden = false, int sats = 125000}) =>
      ArkVtxosPage(
        data: ArkVtxosData(
          hidden: hidden,
          warning: null,
          isEmpty: false,
          activeFilter: ArkVtxoFilterKind.all,
          filters: const [],
          summary: ArkVtxoSummaryData(
            totalSats: BigInt.from(sats),
            liveCount: 0,
            nextExpiryBlocks: null,
          ),
          rows: [
            ArkVtxoRowData(
              id: 'atlas-vtxo',
              sats: BigInt.from(sats),
              tone: ArkVtxoTone.other,
              blocksLeft: 144,
              state: ArkVtxoStateKind.unknown,
            ),
          ],
        ),
        details: null,
        onBack: () {},
        onBoard: null,
        onOpenFilters: () {},
        onOpen: (_) {},
        onRefresh: () async {},
      );

  testWidgets('a VTXO of another state shows its state, not an expiry', (
    tester,
  ) async {
    await mountArk(tester, unknownPage());
    final labels = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .map((s) => s.properties.label)
        .whereType<String>()
        .where((l) => l.startsWith('125,000 sats'))
        .toList();
    expect(labels, isNotEmpty);
    for (final label in labels) {
      expect(label, isNot(contains('Expir')));
    }
  });

  testWidgets('hidden amounts show the placeholder in the list', (
    tester,
  ) async {
    await mountArk(tester, unknownPage(hidden: true));
    expect(find.textContaining('125'), findsNothing);
    expect(find.text('••••'), findsWidgets);
  });

  for (final locale in arkAmountLocales) {
    testWidgets('amounts keep ASCII digits in $locale', (tester) async {
      await mountArk(tester, unknownPage(sats: 1234567), locale: locale);
      expect(
        find.textContaining(arkExpectedGrouping(locale, 1234567)),
        findsWidgets,
      );
    });
  }

  testWidgets('French filters stay accessible at 360dp', (tester) async {
    final semantics = tester.ensureSemantics();
    final selected = <int>[];
    const counts = [20, 20, 12, 20, 20];
    final filters = [
      for (final kind in ArkVtxoFilterKind.values)
        ArkVtxoFilterData(
          kind: kind,
          count: counts[kind.index],
          selected: kind == ArkVtxoFilterKind.expiring,
        ),
    ];
    await mountArk(
      tester,
      Builder(
        builder: (context) => ArkVtxosPage(
          data: ArkVtxosData(
            hidden: false,
            warning: null,
            isEmpty: false,
            activeFilter: ArkVtxoFilterKind.expiring,
            filters: filters,
            summary: null,
            rows: const [],
          ),
          details: null,
          onBack: () {},
          onBoard: null,
          onOpenFilters: () => ArkVtxosFilterSheet.show(
            context,
            filters: filters,
            onSelected: selected.add,
          ),
          onOpen: (_) {},
          onRefresh: () async {},
        ),
      ),
      locale: const Locale('fr'),
    );
    tester.view.physicalSize = const Size(360, 740);
    await tester.pump();
    await tester.tap(find.byTooltip('Filtres'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.getSemantics(find.text('Bientôt expirés 12')),
      isSemantics(
        label: 'Bientôt expirés 12',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(find.text('RÉINITIALISER'));
    await tester.pumpAndSettle();
    expect(selected, [ArkVtxoFilterKind.all.index]);
    semantics.dispose();
  });
}
