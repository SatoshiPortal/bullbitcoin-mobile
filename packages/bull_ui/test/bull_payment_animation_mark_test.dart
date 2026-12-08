import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/widgets.dart' show Directionality, TextDirection;
import 'package:flutter_test/flutter_test.dart';

BullPaymentAnimation _animation(BullPaymentNetwork network) =>
    BullPaymentAnimation(
      network: network,
      phase: BullPaymentPhase.sending,
      progress: BullPaymentProgress(
        steps: const ['Order'],
        completed: 0,
        exchange: network == BullPaymentNetwork.exchange
            ? BullExchangeScene(
                kind: BullExchangeKind.sell,
                wallet: BullExchangeWallet.bitcoin,
                legs: const [BullExchangeLeg.payin],
              )
            : null,
      ),
    );

void main() {
  testWidgets('a failing exchange mark is loaded once, not on every rebuild', (
    tester,
  ) async {
    var loads = 0;
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (message) async {
        loads++;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMessageHandler(
        'flutter/assets',
        null,
      ),
    );

    Future<void> pump(BullPaymentNetwork network) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: _animation(network),
        ),
      );
      await tester.pump();
    }

    await pump(BullPaymentNetwork.exchange);
    final first = loads;
    expect(first, 1);
    for (var i = 0; i < 3; i++) {
      await pump(BullPaymentNetwork.exchange);
    }
    expect(loads, first);

    // Leaving and coming back to the exchange network is a new attempt.
    await pump(BullPaymentNetwork.bitcoin);
    await pump(BullPaymentNetwork.exchange);
    expect(loads, first + 1);
  });
}
