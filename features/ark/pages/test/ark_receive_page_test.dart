import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receive_pages/receive_pages.dart' show ReceiveScaffoldPage;

import 'ark_test_app.dart';

void main() {
  testWidgets('receive is the shared receive frame with Ark networks', (
    tester,
  ) async {
    final selected = <bool>[];
    await mountArk(
      tester,
      ArkReceivePage(
        lightning: false,
        loading: false,
        onSelect: selected.add,
        onBack: () {},
        child: const SizedBox.shrink(),
      ),
    );
    expect(find.byType(ReceiveScaffoldPage), findsOneWidget);
    final tabs = tester.widget<BullTabs>(find.byType(BullTabs));
    expect(tabs.items, ['Ark', 'Lightning']);
    expect(tabs.selected, 'Ark');
    await tester.tap(find.text('LIGHTNING'));
    expect(selected, [true]);
  });
}
