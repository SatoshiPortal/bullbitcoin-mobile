import 'package:address_view_pages/address_view_pages.dart'
    show
        AddressDetailCard,
        AddressesPage,
        AddressesTab,
        AddressViewLocalizations;
import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'address tabs announce selection and render caller rows and errors',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var selected = AddressesTab.receive;
      await tester.pumpWidget(
        wrapWithTheme(
          StatefulBuilder(
            builder: (_, setState) => AddressesPage(
              isLiquid: false,
              selectedTab: selected,
              onTabSelected: (tab) => setState(() => selected = tab),
              errorMessage: selected == AddressesTab.receive
                  ? 'Could not load more addresses'
                  : null,
              loading: false,
              scrollController: scroll,
              itemCount: selected == AddressesTab.receive ? 1 : 0,
              itemBuilder: (_, _) => const AddressDetailCard(
                usageLabel: 'Used',
                indexLabel: 'Index: 0',
                balanceLabel: 'Balance: ',
                address: 'Demo address',
                balance: Text('1,000 sats'),
              ),
            ),
          ),
          localizationsDelegates: const [AddressViewLocalizations.delegate],
        ),
      );

      final receive = find.bySemanticsLabel('Receive');
      final change = find.bySemanticsLabel('Change');
      expect(
        tester.getSemantics(receive),
        isSemantics(label: 'Receive', isButton: true, isSelected: true),
      );
      final address = find.text('Demo address');
      expect(address, findsOneWidget);
      final addressContext = tester.element(address);
      expect(
        tester.widget<Text>(address).style?.color,
        addressContext.bull.primaryText,
      );
      expect(find.text('1,000 sats'), findsOneWidget);
      expect(find.text('Could not load more addresses'), findsOneWidget);
      await tester.tap(change);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(change),
        isSemantics(label: 'Change', isButton: true, isSelected: true),
      );
      expect(find.text('Demo address'), findsNothing);
      expect(find.text('No addresses found'), findsOneWidget);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    },
  );
}
