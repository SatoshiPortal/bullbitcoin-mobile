import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

void main() {
  testWidgets('dispatches receive and send independently', (tester) async {
    final actions = <String>[];
    await tester.pumpWidget(
      wrapWithTheme(
        BullReceiveSendButtons(
          receiveLabel: 'Receive',
          sendLabel: 'Send',
          onReceive: () => actions.add('receive'),
          onSend: () => actions.add('send'),
        ),
      ),
    );

    await tester.tap(find.text('Receive'));
    await tester.tap(find.text('Send'));

    expect(actions, ['receive', 'send']);
  });

  testWidgets('keeps receive available when send is disabled', (tester) async {
    var receives = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullReceiveSendButtons(
          receiveLabel: 'Receive',
          sendLabel: 'Send',
          onReceive: () => receives++,
          onSend: null,
        ),
      ),
    );

    expect(
      tester
          .widget<BullButton>(find.widgetWithText(BullButton, 'Send'))
          .disabled,
      isTrue,
    );
    await tester.tap(find.text('Receive'));
    expect(receives, 1);
  });

  testWidgets('fills both buttons with the action button colours', (
    tester,
  ) async {
    const fill = Color(0xFFE08848);
    const label = Color(0xFF1D1D1D);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: [
            testBullTheme.copyWith(actionButton: fill, onActionButton: label),
            BullShapes.standard,
            BullTypography.standard,
          ],
        ),
        home: Scaffold(
          body: BullReceiveSendButtons(
            receiveLabel: 'Receive',
            sendLabel: 'Send',
            onReceive: () {},
            onSend: () {},
          ),
        ),
      ),
    );

    for (final text in ['Receive', 'Send']) {
      final scope = find.widgetWithText(BullButton, text);
      final container = tester.widget<Container>(
        find.descendant(of: scope, matching: find.byType(Container)).first,
      );
      expect((container.decoration as BoxDecoration).color, fill);
      expect(
        tester
            .widget<BullText>(
              find.descendant(of: scope, matching: find.byType(BullText)),
            )
            .color,
        label,
      );
    }
  });
}
