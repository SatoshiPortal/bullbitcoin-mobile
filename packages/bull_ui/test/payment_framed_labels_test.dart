import 'dart:io';
import 'dart:ui' as ui;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/animations/payment_scenes.dart'
    show PaymentSceneText, PaymentScenes;
import 'package:bull_ui/src/animations/payment_node_layout.dart'
    show layoutBitcoin, paymentColumnX;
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

  for (final (language, steps) in [
    ('en', ['Order placed', 'Broadcast', 'Mempool', 'Confirmed']),
    ('fr', ['Commande passée', 'Diffusion', 'Mempool', 'Confirmé']),
  ]) {
    test('framed Bitcoin labels are not truncated ($language, 411 dp)', () {
      final canvas = TestRecordingCanvas();
      PaymentScenes().paint(
        canvas,
        const ui.Size(411, 302 * 411 / 336),
        network: BullPaymentNetwork.bitcoin,
        phase: BullPaymentPhase.sending,
        elapsed: 3,
        time: 0,
        roll: 0,
        springRoll: 0,
        palette: PaymentAnimationPalette.standard,
        stepCount: steps.length,
        completed: 2,
        text: PaymentSceneText(steps: steps),
        reduced: true,
        framed: true,
      );
      final paragraphs = [
        for (final record in canvas.invocations)
          if (record.invocation.memberName == #drawParagraph)
            record.invocation.positionalArguments.first as ui.Paragraph,
      ];
      expect(paragraphs, isNotEmpty);
      expect(
        paragraphs.where((paragraph) => paragraph.didExceedMaxLines),
        isEmpty,
        reason: 'a label was ellipsized',
      );
    });
  }

  test('the step column sits at x = 30 like the reference', () {
    expect(paymentColumnX, 30);
  });

  test('a sent Bitcoin puts the first status at the bottom', () {
    const labels = ['One', 'Two', 'Three'];
    final sent = layoutBitcoin(count: 3, labels: labels);
    final received = layoutBitcoin(count: 3, labels: labels, incoming: true);
    expect(sent.nodes.first.dy, greaterThan(sent.nodes.last.dy));
    expect(received.nodes.first.dy, lessThan(received.nodes.last.dy));
    expect(sent.nodes.every((n) => n.dx == 30), isTrue);
  });

  testWidgets('a framed scene draws its step labels beside the nodes', (
    tester,
  ) async {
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
                network: BullPaymentNetwork.bitcoin,
                phase: BullPaymentPhase.sending,
                framed: true,
                progress: BullPaymentProgress(
                  steps: ['Detected', 'Negotiation', 'Mempool', 'Confirmed'],
                  completed: 2,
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
    // The framed canvas shows scene y 169..471 over 302 px. Labels sit to the
    // right of the node column (x = 64 for Bitcoin), left of the cube. Without labels only a
    // trace crosses this area (124 bright pixels); with them 566.
    var bright = 0;
    for (var y = 8; y < 296; y++) {
      for (var x = 76; x < 140; x++) {
        final i = (y * 336 + x) * 4;
        if (data.getUint8(i) > 0x80) bright++;
      }
    }
    expect(bright, greaterThan(300), reason: 'no label ink beside the nodes');
  });
}
