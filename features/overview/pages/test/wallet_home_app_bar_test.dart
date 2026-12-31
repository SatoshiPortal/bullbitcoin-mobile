import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview_pages/overview_pages.dart' show WalletHomeAppBar;

void main() {
  for (final unread in [0, 3]) {
    testWidgets('support sits before settings with $unread unread', (
      tester,
    ) async {
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          home: BullSupportScope(
            onContactSupport: (_, {message}) => opened++,
            child: Scaffold(
              appBar: WalletHomeAppBar(
                settingsTooltip: 'Settings',
                supportTooltip: 'Support Chat',
                unreadSupportMessages: unread,
                onOpenSettings: () {},
              ),
            ),
          ),
        ),
      );

      final support = find.byType(BullSupportButton);
      expect(tester.getSize(support), const Size.square(BullSizes.touchTarget));
      expect(
        tester.getCenter(support).dx,
        lessThan(tester.getCenter(find.byTooltip('Settings')).dx),
      );
      expect(find.text('3'), unread == 0 ? findsNothing : findsOneWidget);
      await tester.tap(support);
      expect(opened, 1);
    });
  }
}
