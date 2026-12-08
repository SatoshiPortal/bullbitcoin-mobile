import 'dart:io';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() async {
    // The painter's face is not bundled: stand in the wider bundled Golos.
    final font = [
      File('assets/fonts/GolosText.ttf'),
      File('../../assets/fonts/GolosText.ttf'),
    ].firstWhere((file) => file.existsSync());
    await (FontLoader(
      'League Spartan',
    )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
  });

  testWidgets(
    'a framed Exchange scene draws its step labels beside the nodes',
    (tester) async {
      tester.view.physicalSize = const Size(336, 302);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(336, 302),
              disableAnimations: true,
            ),
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 336,
                height: 302,
                child: BullPaymentAnimation(
                  network: BullPaymentNetwork.exchange,
                  direction: BullPaymentDirection.incoming,
                  phase: BullPaymentPhase.sending,
                  framed: true,
                  progress: BullPaymentProgress(
                    steps: ['Order placed', 'In progress', 'Broadcast', 'Sent'],
                    completed: 2,
                    exchange: BullExchangeScene(
                      kind: BullExchangeKind.buy,
                      wallet: BullExchangeWallet.bitcoin,
                      legs: [
                        BullExchangeLeg.seal,
                        BullExchangeLeg.seal,
                        BullExchangeLeg.payout,
                        BullExchangeLeg.payout,
                      ],
                      broadcastSteps: {2},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      final data = (await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        return image.toByteData();
      }))!;
      // The framed canvas shows scene y 169..471 over 302 px. The step labels
      // sit right of the node column (x = 30), left of the diagram (x >= 150).
      var bright = 0;
      for (var y = 8; y < 296; y++) {
        for (var x = 44; x < 140; x++) {
          final i = (y * 336 + x) * 4;
          if (data.getUint8(i) > 0x80) bright++;
        }
      }
      expect(bright, greaterThan(300), reason: 'no label ink beside the nodes');
    },
  );
}
