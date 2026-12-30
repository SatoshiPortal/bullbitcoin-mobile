import 'package:ark/ark.dart';
import 'package:bull_ark/src/views/ark_receive_view.dart';
import 'package:bull_ui/bull_ui.dart' show BullQrCode, ValueKey;
import 'package:ark_pages/ark_pages.dart' show ArkReceivePage;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size;
import 'package:primitives/primitives.dart';

import 'ark_information_widget_test.dart' show app;
import 'ark_receive_flow_test.dart' show controller;
import 'fake_ark_client.dart';

void main() {
  for (final kind in [ArkDestinationKind.ark, ArkDestinationKind.bolt11]) {
    testWidgets('ready $kind shows its exact QR above its named value', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = FakeArkClient()
        ..destination = Ok(
          ArkReceiveDestination(
            kind: kind,
            value: 'public-layout-fixture-$kind',
          ),
        );
      final cubit = controller(client);
      addTearDown(cubit.close);
      await cubit.request(
        lightning: kind == ArkDestinationKind.bolt11,
        amount: '1000',
      );
      await tester.pumpWidget(app(ArkReceiveView(cubit: cubit)));
      await tester.pumpAndSettle();
      expect(find.byType(ArkReceivePage), findsOneWidget);
      final qr = tester.widget<BullQrCode>(find.byType(BullQrCode));
      // The QR spans the content width: the 390 screen less 16 each side.
      expect(qr.size, 358);
      final square = find.byKey(const ValueKey('ark-receive-qr'));
      expect(tester.getSize(square), const Size(358, 358));
      expect(tester.getCenter(square).dx, 195);
      expect(qr.data, 'public-layout-fixture-$kind');
      // The published kind names the value under the QR for a screen reader.
      final name = kind == ArkDestinationKind.ark ? 'Address' : 'Invoice';
      final value = find.bySemanticsLabel('$name: public-layout-fixture-$kind');
      expect(value, findsOneWidget);
      expect(
        tester.getTopLeft(value).dy,
        greaterThan(tester.getBottomLeft(square).dy),
      );
      expect(tester.takeException(), isNull);
      expect(client.calls, ['receive']);
    });
  }
}
