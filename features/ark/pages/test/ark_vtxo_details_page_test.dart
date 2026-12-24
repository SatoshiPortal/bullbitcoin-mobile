import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show
        ArkVtxoDetailRowData,
        ArkVtxoDetailTone,
        ArkVtxoDetailsCopy,
        ArkVtxoDetailsData,
        ArkVtxoDetailsPage;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('the VTXO detail exposes its resolved warning and renew action', (
    tester,
  ) async {
    var requests = 0;
    await mountArk(
      tester,
      BullScaffold(
        body: ArkVtxoDetailsPage(
          data: const ArkVtxoDetailsData(
            amount: '125,000 sats',
            headline: 'Expiring',
            warning: null,
            note: 'Renew to extend expiry',
            noteWarning: true,
            canRenew: true,
            tone: ArkVtxoDetailTone.expiring,
            rows: [
              ArkVtxoDetailRowData(label: 'State', displayValue: 'Expiring'),
            ],
          ),
          copy: const ArkVtxoDetailsCopy(
            vtxoDetails: 'VTXO details',
            vtxosRenew: 'Renew',
          ),
          onBack: () {},
          onRenew: () => requests++,
        ),
      ),
    );

    expect(find.text('125,000 sats'), findsOneWidget);
    expect(find.text('Renew to extend expiry'), findsOneWidget);
    final renew = find.bySemanticsLabel('Renew');
    expect(renew, findsOneWidget);
    await tester.tap(renew);
    expect(requests, 1);
  });

  testWidgets('a VTXO identifier opens its sheet and copies the full value', (
    tester,
  ) async {
    const id =
        '9f52dc08b371f4336f78a772bcf470ace23ae13404617ddcc0ade751a4074ef1:0';
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments case {'text': final String value}
          when call.method == 'Clipboard.setData') {
        clipboard.add(value);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await mountArk(
      tester,
      const BullScaffold(
        body: ArkVtxoDetailsPage(
          data: ArkVtxoDetailsData(
            amount: '125,000 sats',
            headline: 'Active',
            warning: null,
            note: null,
            noteWarning: false,
            canRenew: false,
            tone: ArkVtxoDetailTone.active,
            rows: [
              ArkVtxoDetailRowData(
                label: 'VTXO ID',
                displayValue: '9f52dc08…4ef1:0',
                copyValue: id,
                copiedMessage: 'VTXO ID copied',
                copyLabel: 'Copy',
              ),
            ],
          ),
          copy: ArkVtxoDetailsCopy(
            vtxoDetails: 'VTXO details',
            vtxosRenew: 'Renew',
          ),
          onBack: _inert,
          onRenew: null,
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('VTXO ID: 9f52dc08…4ef1:0'));
    await tester.pumpAndSettle();
    expect(find.byType(BullIdentifierSheet), findsOneWidget);
    expect(find.text(id), findsOneWidget);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is BullButton && widget.label == 'Copy',
      ),
    );
    expect(clipboard, [id]);
    await tester.pump();
    expect(find.text('VTXO ID copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });
}

void _inert() {}
