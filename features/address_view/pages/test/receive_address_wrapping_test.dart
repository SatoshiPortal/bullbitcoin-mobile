import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:address_view_pages/address_view_pages.dart'
    show ReceiveAddressText;

void main() {
  Widget field({
    required String value,
    required Widget validAddress,
    required bool wrapValidAddress,
  }) => wrapWithTheme(
    BullPaymentDestinationInput(
      value: value,
      onChanged: (_) {},
      label: 'Destination',
      hint: 'Address',
      pasteLabel: 'Paste',
      scanLabel: 'Scan',
      clearLabel: 'Clear',
      onPaste: () {},
      onScan: () {},
      onClear: () {},
      validAddress: validAddress,
      kind: 'Bitcoin address',
      wrapValidAddress: wrapValidAddress,
    ),
  );

  testWidgets('a recognised address shows whole when the field wraps it', (
    tester,
  ) async {
    const address =
        'lq1qqvxk052kf3qtkxmrakx50a9gc3smqad2ync54hzntjt980kfej9kkfe0247rp5h4yz'
        'mdftsahhw64uy8pzfe7cpg4fgykm7cv';
    Widget shown({required bool wrap}) => field(
      value: address,
      wrapValidAddress: wrap,
      validAddress: ReceiveAddressText(
        address,
        wrap: wrap,
        onOpen: () {},
        onCopy: () {},
      ),
    );
    double fieldHeight() => tester
        .getSize(
          find
              .ancestor(
                of: find.byType(ReceiveAddressText),
                matching: find.byType(Container),
              )
              .first,
        )
        .height;

    await tester.pumpWidget(shown(wrap: false));
    expect(find.text(address), findsNothing);
    expect(fieldHeight(), 56);

    await tester.pumpWidget(shown(wrap: true));
    expect(find.text(address), findsOneWidget);
    expect(fieldHeight(), greaterThan(56));
    expect(tester.takeException(), isNull);
  });
}
