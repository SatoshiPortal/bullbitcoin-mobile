import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bull_ui/src/animations/bull_payment_progress.dart';
import 'package:bull_ui/src/animations/payment_scenes.dart';
import 'package:bull_ui/src/theme/payment_animation_palette.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Uint8List> paint(
    BullPaymentNetwork network,
    BullPaymentDirection direction,
    BullPaymentPhase phase, {
    double elapsed = 3,
    double time = 0,
    BullPaymentRefund? refund,
    bool framed = false,
    bool reduced = true,
    double? sentElapsed,
  }) async {
    final recorder = ui.PictureRecorder();
    final height = framed ? 302 : 696;
    PaymentScenes().paint(
      ui.Canvas(recorder),
      ui.Size(336, height.toDouble()),
      network: network,
      direction: direction,
      phase: phase,
      elapsed: elapsed,
      time: time,
      roll: 0,
      springRoll: 0,
      palette: PaymentAnimationPalette.standard,
      stepCount: 2,
      completed: phase == BullPaymentPhase.success ? 2 : 1,
      refund: refund,
      reduced: reduced,
      framed: framed,
      sentElapsed: sentElapsed,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(336, height);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    picture.dispose();
    if (bytes == null) throw StateError('Could not read scene pixels');
    return bytes.buffer.asUint8List();
  }

  int coloredPixels(Uint8List bytes, int top, int bottom) {
    var count = 0;
    for (var y = top; y < bottom; y++) {
      for (var x = 308; x < 325; x++) {
        final i = (y * 336 + x) * 4;
        final red = bytes[i], green = bytes[i + 1], blue = bytes[i + 2];
        if ((red - green).abs() > 30 || (green - blue).abs() > 30) count++;
      }
    }
    return count;
  }

  for (final network in [
    BullPaymentNetwork.bitcoin,
    BullPaymentNetwork.liquid,
  ]) {
    for (final phase in [BullPaymentPhase.sending, BullPaymentPhase.success]) {
      test(
        '$network $phase shares a scene with a static direction cue',
        () async {
          final send = await paint(
            network,
            BullPaymentDirection.outgoing,
            phase,
          );
          final receive = await paint(
            network,
            BullPaymentDirection.incoming,
            phase,
          );
          expect(
            coloredPixels(send, 226, 241),
            greaterThan(coloredPixels(receive, 226, 241)),
          );
          expect(
            coloredPixels(receive, 400, 415),
            greaterThan(coloredPixels(send, 400, 415)),
          );
          var different = false;
          // The Bitcoin step column reads bottom-up when sending and
          // top-down when receiving (reference layoutBitcoin), so only the
          // block area, right of the column and its labels, is compared.
          final from = network == BullPaymentNetwork.bitcoin ? 124 : 0;
          for (var y = 0; y < 696; y++) {
            for (var x = from; x < 306; x++) {
              final i = (y * 336 + x) * 4;
              if (send[i] != receive[i] ||
                  send[i + 1] != receive[i + 1] ||
                  send[i + 2] != receive[i + 2]) {
                different = true;
                break;
              }
            }
            if (different) break;
          }
          expect(
            different,
            isFalse,
            reason: 'only the direction cue may differ',
          );
        },
      );
    }
  }

  test('Bitcoin block remains fixed after confirmation and failure', () async {
    for (final direction in BullPaymentDirection.values) {
      final failed = await paint(
        BullPaymentNetwork.bitcoin,
        direction,
        BullPaymentPhase.failed,
        time: 40,
      );
      final laterFailed = await paint(
        BullPaymentNetwork.bitcoin,
        direction,
        BullPaymentPhase.failed,
        elapsed: 9,
        time: 90,
      );
      final confirmed = await paint(
        BullPaymentNetwork.bitcoin,
        direction,
        BullPaymentPhase.success,
        time: 20,
      );
      final laterConfirmed = await paint(
        BullPaymentNetwork.bitcoin,
        direction,
        BullPaymentPhase.success,
        elapsed: 9,
        time: 90,
      );
      for (var y = 245; y < 395; y++) {
        for (var x = 150; x < 260; x++) {
          final i = (y * 336 + x) * 4;
          for (var channel = 0; channel < 4; channel++) {
            expect(failed[i + channel], laterFailed[i + channel]);
            expect(confirmed[i + channel], laterConfirmed[i + channel]);
          }
        }
      }
    }
  });

  test(
    'Bitcoin failure and refund draw distinct terminal cues after fading',
    () async {
      Future<Uint8List> failure(double t, [BullPaymentRefund? refund]) => paint(
        BullPaymentNetwork.bitcoin,
        BullPaymentDirection.incoming,
        BullPaymentPhase.failed,
        framed: true,
        reduced: false,
        elapsed: t,
        refund: refund,
      );
      final initial = await failure(0);
      final beforeBadge = await failure(1.5);
      final failed = await failure(2);
      final refunded = await failure(2, BullPaymentRefund.done);
      final available = await failure(2, BullPaymentRefund.available);
      int pixels(Uint8List bytes, bool Function(int, int, int) matches) {
        var count = 0;
        for (var y = 50; y < 245; y++) {
          for (var x = 95; x < 305; x++) {
            final i = (y * 336 + x) * 4;
            if (matches(bytes[i], bytes[i + 1], bytes[i + 2])) count++;
          }
        }
        return count;
      }

      bool red(int r, int g, int b) => r > 120 && r > g + 90 && r > b + 90;
      bool white(int r, int g, int b) => r > 210 && g > 210 && b > 210;
      bool bright(int r, int g, int b) => r > 115 && g > 115 && b > 115;
      expect(
        pixels(initial, bright),
        greaterThan(pixels(beforeBadge, bright) + 100),
      );
      expect(pixels(beforeBadge, red), 0);
      expect(pixels(failed, red), greaterThan(250));
      expect(
        pixels(failed, white),
        greaterThan(20),
      ); // Cross inside the red field.
      expect(pixels(refunded, red), 0);
      expect(
        pixels(refunded, white),
        greaterThan(pixels(available, white) + 250),
      );
      expect(pixels(available, red), 0);
    },
  );

  test('cube V2 fills its front face without a success badge', () async {
    int greenPixels(Uint8List bytes, {bool opaque = false}) {
      final success = PaymentAnimationPalette.standard.success.toARGB32();
      var count = 0;
      for (var y = 110; y < 195; y++) {
        for (var x = 150; x < 270; x++) {
          final i = (y * 336 + x) * 4;
          final red = bytes[i], green = bytes[i + 1], blue = bytes[i + 2];
          if (opaque
              ? red == ((success >> 16) & 255) &&
                    green == ((success >> 8) & 255) &&
                    blue == (success & 255)
              : green > red + 15 && green > blue + 15) {
            count++;
          }
        }
      }
      return count;
    }

    final success = await paint(
      BullPaymentNetwork.bitcoin,
      BullPaymentDirection.incoming,
      BullPaymentPhase.success,
      framed: true,
    );
    final failure = await paint(
      BullPaymentNetwork.bitcoin,
      BullPaymentDirection.incoming,
      BullPaymentPhase.failed,
      framed: true,
    );
    final refunded = await paint(
      BullPaymentNetwork.bitcoin,
      BullPaymentDirection.incoming,
      BullPaymentPhase.failed,
      refund: BullPaymentRefund.done,
      framed: true,
    );
    final refundable = await paint(
      BullPaymentNetwork.bitcoin,
      BullPaymentDirection.incoming,
      BullPaymentPhase.failed,
      refund: BullPaymentRefund.available,
      framed: true,
    );
    expect(greenPixels(success), greaterThan(100));
    expect(greenPixels(success, opaque: true), 0);
    expect(greenPixels(failure), 0);
    expect(greenPixels(refunded), 0);
    expect(greenPixels(refundable), 0);

    // The frame origin moved to the top of the illustration. A bright flash
    // lights the area around the cube only at the observed sent moment.
    final flash = await paint(
      BullPaymentNetwork.bitcoin,
      BullPaymentDirection.incoming,
      BullPaymentPhase.sending,
      framed: true,
      reduced: false,
      sentElapsed: .06,
    );
    final settled = await paint(
      BullPaymentNetwork.bitcoin,
      BullPaymentDirection.incoming,
      BullPaymentPhase.sending,
      framed: true,
      sentElapsed: 2,
    );
    const outsideCube = (64 * 336 + 280) * 4;
    expect(flash[outsideCube], greaterThan(settled[outsideCube] + 100));
    expect(greenPixels(settled), greaterThan(100));
  });
}
