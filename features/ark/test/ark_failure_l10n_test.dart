import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/presentation/ark_failure_l10n.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountSnapshot;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Builder, SizedBox;
import 'package:primitives/primitives.dart';

import 'ark_information_widget_test.dart' show app;

void main() {
  for (final hidden in [false, true]) {
    testWidgets(
      'the unfunded exit fees message ${hidden ? 'hides' : 'names'} the amount',
      (tester) async {
        late String message;
        await tester.pumpWidget(
          app(
            Builder(
              builder: (context) {
                message = ArkExitFeesUnfundedFailure(Sats.fromInt(150000))
                    .toTranslated(context);
                return const SizedBox.shrink();
              },
            ),
            amountPreferences: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hidden,
              isReady: true,
            ),
          ),
        );
        expect(message, contains('Add at least '));
        expect(message.contains('150,000'), !hidden);
        if (hidden) expect(message, contains('••••'));
      },
    );
  }
}
