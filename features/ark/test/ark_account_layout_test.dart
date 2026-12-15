import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show CustomScrollView, Offset, Scrollable, ScrollableState, Size;
import 'package:primitives/primitives.dart';

import 'ark_account_view_test.dart' as wallet;
import 'ark_information_widget_test.dart' show app;

void main() {
  testWidgets('wallet payment actions stay visible together while scrolling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = wallet.Client()
      ..snapshot = Ok(
        wallet.observation(
          movements: [
            for (var i = 0; i < 12; i++)
              ArkMovement(
                id: 'movement-$i',
                kind: ArkMovementKind.board,
                status: ArkMovementStatus.successful,
                amount: Sats.fromInt(1000 + i),
                createdAt: DateTime.utc(2026, 11, 4),
              ),
          ],
        ),
      );
    final cubit = wallet.controller(client);
    final calls = <String>[];
    await tester.pumpWidget(app(wallet.screen(cubit, calls)));
    await tester.pump();
    final receive = find.widgetWithText(BullButton, 'Receive');
    final send = find.widgetWithText(BullButton, 'Send');
    final receiveBefore = tester.getRect(receive);
    final sendBefore = tester.getRect(send);
    expect(receiveBefore.top, sendBefore.top);
    expect(receiveBefore.right, lessThan(sendBefore.left));
    expect(receiveBefore.bottom, lessThanOrEqualTo(844));
    expect(receive.hitTestable(), findsOneWidget);
    expect(send.hitTestable(), findsOneWidget);
    final viewport = find.byType(CustomScrollView);
    final scrollable = find.descendant(
      of: viewport,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable.first).position;
    final balance = find.byKey(const ValueKey('ark-wallet-balance'));
    final balanceTopBefore = tester.getTopLeft(balance).dy;
    final offsetBefore = position.pixels;
    // Stop with the card still in the viewport; a fling can unmount its sliver.
    final touch = await tester.startGesture(tester.getCenter(viewport));
    for (var i = 1; i <= 5; i++) {
      await touch.moveBy(
        const Offset(0, -18),
        timeStamp: Duration(milliseconds: 60 * i),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    await touch.up(timeStamp: const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final travel = position.pixels - offsetBefore;
    expect(travel, greaterThan(0));
    expect(
      balanceTopBefore - tester.getTopLeft(balance).dy,
      closeTo(travel, .01),
    );
    expect(tester.getRect(receive), receiveBefore);
    expect(tester.getRect(send), sendBefore);
    await tester.tap(receive);
    await tester.tap(send);
    expect(calls, ['receive', 'send']);
    expect(client.calls, ['read']);
    expect(tester.takeException(), isNull);
  });
}
