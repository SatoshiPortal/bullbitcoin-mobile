import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the card is the quiet zone: outlined, two modules, a mark', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        home: const Center(
          child: BullQrCard(
            data: 'bitcoin:bc1qdeposit',
            size: 200,
            logo: SizedBox.square(key: Key('mark'), dimension: 10),
            semanticsLabel: 'QR code',
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(BullQrCard)), const Size(200, 200));
    final code = tester.widget<BullQrCode>(find.byType(BullQrCode));
    expect(code.quietZone, 2);
    expect(code.fill, isTrue);
    expect(code.size, 198);
    expect(code.semanticsLabel, 'QR code');
    expect(find.byKey(const Key('mark')), findsOneWidget);
    final card = tester.widget<Container>(
      find
          .ancestor(
            of: find.byType(BullQrCode),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(
      card.decoration,
      isA<BoxDecoration>().having((d) => d.border, 'border', isNotNull),
    );
  });
}
