import 'package:ark/ark.dart';
import 'package:bull_ark/src/ark_exit_start_sheet.dart';
import 'package:bull_ark/src/data/ark_repository_impl.dart';
import 'package:bull_ark/src/domain/usecases/confirm_ark_operation_usecase.dart';
import 'package:bull_ark/src/domain/usecases/quote_ark_operation_usecase.dart';
import 'package:bull_ark/src/presentation/ark_operation_cubit.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountSnapshot;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;
import 'package:primitives/primitives.dart';

import 'ark_information_widget_test.dart' show app;
import 'ark_operations_test.dart' show account, Preferences;
import 'fake_ark_client.dart';

void main() {
  for (final hidden in [false, true]) {
    testWidgets(
      'the emergency exit sheet ${hidden ? 'masks' : 'shows'} what it moves '
      'and what it costs',
      (tester) async {
        final owner = account();
        final client = FakeArkClient()
          ..quoted = const Err(ArkUnavailableFailure());
        final repository = ArkRepositoryImpl(client);
        final estimate = ArkQuote(
          id: 'exit-estimate',
          account: owner,
          generation: 1,
          chainSource: Uri.parse('http://localhost:3000'),
          configGeneration: 1,
          kind: ArkOperationKind.emergencyExit,
          amount: Sats.fromInt(123456),
          fee: Sats.fromInt(2345),
          net: Sats.fromInt(119999),
          claimFee: Sats.fromInt(1112),
          selectedIds: ['selected'],
          observedTip: 100,
          validUntil: DateTime.utc(2030),
        );
        var ids = 0;
        await tester.pumpWidget(
          app(
            Scaffold(
              body: ArkExitStartSheet(
                account: owner,
                ids: const ['selected'],
                allEligible: true,
                estimate: estimate,
                quote: (request) {
                  final cubit = ArkOperationCubit(
                    QuoteArkOperationUsecase(repository, Preferences()),
                    ConfirmArkOperationUsecase(repository, Preferences()),
                    () => 'attempt-${++ids}',
                    account: owner,
                    request: request,
                  );
                  addTearDown(cubit.close);
                  return cubit;
                },
              ),
            ),
            amountPreferences: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hidden,
              isReady: true,
            ),
          ),
        );
        await tester.pump();
        for (final amount in ['123,456', '2,345', '1,112', '119,999']) {
          expect(
            find.textContaining(amount),
            hidden ? findsNothing : findsWidgets,
            reason: amount,
          );
        }
        if (hidden) expect(find.text('••••'), findsNWidgets(4));
      },
    );
  }
}
