import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'wallet details shows caller values and the two enabled actions',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final taps = <String>[];
      await tester.pumpWidget(
        wrapWithTheme(
          WalletDetailsPage(
            title: 'Savings',
            deleteLabel: 'Delete wallet?',
            deletingMessage: 'Deleting wallet…',
            addressesLabel: 'Addresses',
            copyLabel: 'Copy',
            copiedMessage: 'Copied',
            fields: const [
              (label: 'Fingerprint', value: 'demo', copyable: false),
              (
                label: 'Descriptor',
                value: 'DEMO_DESCRIPTOR_NOT_VALID',
                copyable: true,
              ),
            ],
            showDelete: true,
            onDelete: () => taps.add('delete'),
            onOpenAddresses: () => taps.add('addresses'),
          ),
        ),
      );

      expect(find.byType(BullCopyField), findsOneWidget);
      expect(find.text('DEMO_DESCRIPTOR_NOT_VALID'), findsOneWidget);
      final addresses = find.bySemanticsLabel('Addresses');
      expect(
        tester.getSemantics(addresses),
        isSemantics(label: 'Addresses', isButton: true, isEnabled: true),
      );
      await tester.tap(find.byTooltip('Delete wallet?'));
      await tester.tap(addresses);
      expect(taps, ['delete', 'addresses']);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    },
  );
}
