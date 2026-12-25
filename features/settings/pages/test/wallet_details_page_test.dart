import 'package:settings_pages/settings_pages.dart' show WalletDetailsPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'wallet details shows caller values, the two enabled actions and the identifier sheet',
    (tester) async {
      final writes = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.arguments case {'text': final String value}
            when call.method == 'Clipboard.setData') {
          writes.add(value);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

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

      expect(find.byType(BullCopyField), findsNothing);
      expect(find.text('demo'), findsOneWidget);
      final descriptor = find.byWidgetPredicate(
        (widget) =>
            widget is BullTextLink &&
            widget.text == bullShortIdentifier('DEMO_DESCRIPTOR_NOT_VALID'),
      );
      expect(descriptor, findsOneWidget);
      expect(
        tester.getSemantics(descriptor),
        isSemantics(
          label: 'Descriptor: DEMO_DESCRIPTOR_NOT_VALID',
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
          hasLongPressAction: true,
          onLongPressHint: 'Copy',
          customActions: const [CustomSemanticsAction(label: 'Copy')],
        ),
      );
      final addresses = find.bySemanticsLabel('Addresses');
      expect(
        tester.getSemantics(addresses),
        isSemantics(label: 'Addresses', isButton: true, isEnabled: true),
      );
      await tester.tap(find.byTooltip('Delete wallet?'));
      await tester.tap(addresses);
      expect(taps, ['delete', 'addresses']);

      await tester.longPress(descriptor);
      await tester.pump();
      expect(writes, ['DEMO_DESCRIPTOR_NOT_VALID']);
      expect(find.text('Copied'), findsOneWidget);
      expect(find.byType(BullIdentifierSheet), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      await tester.tap(descriptor);
      await tester.pumpAndSettle();
      expect(find.byType(BullIdentifierSheet), findsOneWidget);
      expect(find.text('DEMO_DESCRIPTOR_NOT_VALID'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is BullButton && widget.label == 'Copy',
        ),
        findsOneWidget,
      );
      Navigator.of(tester.element(find.byType(BullIdentifierSheet))).pop();
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    },
  );
}
