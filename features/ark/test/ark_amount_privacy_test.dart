import 'package:bull_ark/src/domain/ark_display_data_port.dart';
import 'package:bull_ark/src/ark_review.dart';
import 'package:bull_ark/src/views/ark_board_amount_view.dart';
import 'package:bull_ark/src/views/ark_exit_request_view.dart';
import 'package:bull_ark/src/views/ark_payment_view.dart';
import 'package:bull_ark/src/views/ark_vtxos_view.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Builder;
import 'package:primitives/primitives.dart';

import 'ark_account_view_test.dart' as wallet;
import 'ark_exit_request_view_test.dart' as request;
import 'ark_exits_view_test.dart' as exits;
import 'ark_information_widget_test.dart' show app, config;
import 'ark_operations_test.dart' show account;
import 'ark_payment_cubit_test.dart' as payment;
import 'ark_vtxos_view_test.dart' as vtxos;

void main() {
  final preferences = <BullAmountSnapshot?>[
    null,
    const BullAmountSnapshot(
      unit: BitcoinUnit.sats,
      hideAmounts: false,
      isReady: false,
    ),
    const BullAmountSnapshot(
      unit: BitcoinUnit.sats,
      hideAmounts: true,
      isReady: true,
    ),
  ];
  for (var index = 0; index < preferences.length; index++) {
    testWidgets(
      'passive Ark amounts remain private in preference state $index',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final controller = wallet.controller(
            wallet.Client()..snapshot = Ok(wallet.observation()),
          );
          final sender = payment.PaymentRig();
          final accountView = wallet.screen(controller, []);
          final screens = <Widget>[
            accountView,
            ArkBoardAmountView(
              config: config(),
              onReviewRequest: (_, _) {},
              displayData: ArkDisplayData(
                account: account(),
                walletId: 'source',
                available: Sats.fromInt(1234),
              ),
            ),
            ArkPaymentView(
              cubit: sender.cubit,
              initialDestination: payment.destination,
              observedSpendable: Sats.fromInt(1234),
              onReconcile: () {},
            ),
            ArkVtxosView(
              snapshot: vtxos.view(),
              renewalThresholdBlocks: 1008,
              onRenew: (_) async => false,
            ),
            exits.Harness(exits.view()).screen,
            ArkExitRequestView(snapshot: request.inventory(), onReview: (_) {}),
          ];
          for (final screen in screens) {
            await tester.pumpWidget(
              app(screen, amountPreferences: preferences[index]),
            );
            await tester.pumpAndSettle();
            for (final amount in [
              '1,234 sats',
              '1234 sats',
              '1,234',
              '1234',
              '1,000 sats',
              '1000 sats',
              '1000',
              '42',
              '56',
            ]) {
              expect(
                find.text(amount),
                findsNothing,
                reason: screen.runtimeType.toString(),
              );
            }
            expect(
              find.text(switch (screen) {
                ArkPaymentView() => '•••• available',
                _ when identical(screen, accountView) => '**',
                _ => '••••',
              }),
              findsWidgets,
              reason: screen.runtimeType.toString(),
            );
            if (screen is ArkPaymentView) {
              expect(find.textContaining(RegExp(r'\b1,?234\b')), findsNothing);
            }
            expect(find.bySemanticsLabel(RegExp(r'\b1,?234\b')), findsNothing);
          }
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  testWidgets(
    'payment review hides amounts and direction while keeping confirmation',
    (tester) async {
      final rig = payment.PaymentRig();
      await rig.ready();
      await tester.pumpWidget(
        app(
          ArkPaymentView(cubit: rig.cubit, onReconcile: () {}),
          amountPreferences: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: true,
            isReady: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final debit = tester.widget<BullAmountHero>(find.byType(BullAmountHero));
      expect(
        (debit.amount, debit.unit, debit.sign),
        ('••••', 'sats', BullAmountSign.none),
      );
      expect(find.text('+900 sats'), findsNothing);
      expect(find.text('−1,000 sats'), findsNothing);
      expect(find.bySemanticsLabel('Fees: ••••'), findsOneWidget);
      expect(find.bySemanticsLabel('Confirm'), findsOneWidget);
      expect(rig.client.calls, ['quote']);
    },
  );

  testWidgets('hidden estimated Ark fee omits the approximation marker', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => arkReviewFees(
            context,
            total: Sats.fromInt(27),
            lines: [],
            estimated: true,
          ),
        ),
        amountPreferences: const BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: true,
          isReady: true,
        ),
      ),
    );
    expect(find.bySemanticsLabel('Fees: ••••'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('≈|−27')), findsNothing);
  });
}
