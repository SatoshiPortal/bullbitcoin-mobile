import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:address_view_pages/address_view_pages.dart'
    show PaymentDestinationContent;

void main() {
  Widget field({required String value}) => wrapWithTheme(
    Center(
      child: SizedBox(
        width: 250,
        child: PaymentDestinationContent(
          value: value,
          enabled: true,
          keyboardType: TextInputType.text,
          onChanged: (_) {},
          label: 'Destination',
          hint: 'Address',
          scanLabel: 'Scan',
          clearLabel: 'Clear',
          onScan: () {},
          recognised: true,
          kind: 'Liquid address',
        ),
      ),
    ),
  );

  testWidgets('a recognised address shows in full in its value sheet', (
    tester,
  ) async {
    const address =
        'lq1qqvxk052kf3qtkxmrakx50a9gc3smqad2ync54hzntjt980kfej9kkfe0247rp5h4yz'
        'mdftsahhw64uy8pzfe7cpg4fgykm7cv';
    await tester.pumpWidget(field(value: address));
    expect(find.text(address), findsNothing);
    final destination = find.byType(PaymentDestinationContent);
    expect(tester.getSize(destination).height, greaterThanOrEqualTo(64));
    await tester.tap(find.byType(BullValueLink));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      address,
    );
    expect(tester.takeException(), isNull);
  });
}
