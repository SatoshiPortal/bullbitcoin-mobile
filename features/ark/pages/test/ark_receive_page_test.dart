import 'package:ark_pages/ark_pages.dart'
    show ArkReceiveCopy, ArkReceiveData, ArkReceivePage;
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets(
    'receive displays a labelled QR and reports copying its address',
    (tester) async {
      final copied = <String>[];
      await mountArk(
        tester,
        ArkReceivePage(
          data: const ArkReceiveData(
            lightning: false,
            loading: false,
            destination: 'atlas-demo-address',
            failure: null,
            destinationLabel: 'Address',
            qrLabel: 'Ark address QR',
          ),
          copy: const ArkReceiveCopy(
            receive: 'Receive',
            receiveTabArk: 'Ark',
            receiveTabLightning: 'Lightning',
            amountLabel: 'Amount',
            unavailable: 'Unavailable',
            generate: 'Create request',
          ),
          amountInput: null,
          facts: null,
          onBack: () {},
          onSelect: (_) {},
          onCopy: copied.add,
          onGenerate: null,
        ),
      );
      expect(find.bySemanticsLabel('Ark address QR'), findsOneWidget);
      expect(find.bySemanticsLabel('atlas-demo-address'), findsOneWidget);
      await tester.tap(find.text('atlas-demo-address'));
      expect(copied, ['atlas-demo-address']);
    },
  );
}
