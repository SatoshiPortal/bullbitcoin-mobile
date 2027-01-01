import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ark/src/presentation/ark_payment_cubit.dart';
import 'package:bull_ark/src/views/ark_board_view.dart';
import 'package:bull_ark/src/views/ark_payment_view.dart';
import 'package:bull_ui/bull_ui.dart' show BullPaymentTransition, Navigator;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialPageRoute, Text;
import 'package:primitives/primitives.dart';

import 'ark_board_view_test.dart' as board;
import 'ark_information_widget_test.dart' show app;
import 'ark_payment_cubit_test.dart' show PaymentRig, destination;
import 'ark_payment_view_test.dart' show action, frame;

void main() {
  for (final animated in [true, false]) {
    final mode = 'animations ${animated ? 'on' : 'off'}';

    testWidgets('back never returns to the form of a sent payment, $mode', (
      tester,
    ) async {
      final r = PaymentRig();
      r.client.submitted = Ok(
        ArkOperation(
          id: 'payment-1',
          kind: ArkOperationKind.payment,
          status: ArkOperationStatus.pending,
          chainSource: Uri.parse('http://localhost:3000'),
          configGeneration: 1,
        ),
      );
      var homes = 0;
      await tester.pumpWidget(app(const Text('Form')));
      unawaited(
        Navigator.of(tester.element(find.text('Form'))).push(
          MaterialPageRoute<void>(
            builder: (_) => ArkPaymentView(
              cubit: r.cubit,
              initialDestination: destination,
              onReconcile: () {},
              onHome: () => homes++,
              readPaymentAnimations: () async => animated,
            ),
          ),
        ),
      );
      await frame(tester);
      await r.ready();
      await frame(tester);
      action(tester, 'Confirm').onPressed();
      await frame(tester);
      await frame(tester);
      expect(r.cubit.state, isA<ArkPaymentSubmitted>());
      expect(
        find.byType(BullPaymentTransition),
        animated ? findsOneWidget : findsNothing,
      );
      if (animated) {
        // From the details, back is only back to the status.
        action(tester, 'Details').onPressed();
        await frame(tester);
        await tester.binding.handlePopRoute();
        await frame(tester);
        expect(homes, 0);
      }
      await tester.binding.handlePopRoute();
      await frame(tester);
      expect(homes, 1);
      expect(find.byType(ArkPaymentView), findsOneWidget);
    });

    testWidgets('back never returns to the form of a sent Board, $mode', (
      tester,
    ) async {
      final rig = board.Rig()..readAnimations = () async => animated;
      await tester.pumpWidget(app(const Text('Form')));
      unawaited(
        Navigator.of(tester.element(find.text('Form')))
            .push(MaterialPageRoute<void>(builder: (_) => rig.screen)),
      );
      await frame(tester);
      unawaited(rig.cubit.prepare(Sats.fromInt(1000)));
      await frame(tester);
      await frame(tester);
      rig.funding.confirmed = Ok(
        ArkOperation(
          id: 'original-operation',
          kind: ArkOperationKind.board,
          status: ArkOperationStatus.pending,
          chainSource: Uri.parse('http://localhost:3000'),
          configGeneration: 1,
        ),
      );
      board.button(tester, 'Confirm').onPressed();
      await frame(tester);
      await frame(tester);
      await tester.binding.handlePopRoute();
      await frame(tester);
      expect(rig.closes, 1);
      expect(find.byType(ArkBoardView), findsOneWidget);
    });
  }
}
