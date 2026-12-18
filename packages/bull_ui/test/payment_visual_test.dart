import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/animations/payment_scenes.dart' show PaymentScenes;
import 'package:flutter_test/flutter_test.dart';

Future<ByteData> raster(
  WidgetTester tester, {
  required BullPaymentNetwork network,
  bool framed = false,
}) async {
  final recorder = ui.PictureRecorder();
  PaymentScenes().paint(
    ui.Canvas(recorder),
    const ui.Size(336, 696),
    network: network,
    phase: BullPaymentPhase.sending,
    elapsed: 1,
    time: 1,
    roll: 0,
    springRoll: 0,
    palette: PaymentAnimationPalette.standard,
    framed: framed,
    setup: network == BullPaymentNetwork.appSetup
        ? BullAppSetupScene(owners: const [], phases: const [])
        : null,
  );
  final picture = recorder.endRecording();
  final data = await tester.runAsync(() async {
    final image = await picture.toImage(336, 696);
    return image.toByteData();
  });
  return data!;
}

int pixel(ByteData d, int x, int y) {
  final i = (y * 336 + x) * 4;
  return (d.getUint8(i) << 16) | (d.getUint8(i + 1) << 8) | d.getUint8(i + 2);
}

void main() {
  test('palette uses the theme colours', () {
    const p = PaymentAnimationPalette.standard;
    expect(p.background, AppColors.dark.background);
    expect(p.background, const Color(0xFF000000));
    expect(p.foreground, AppColors.dark.text);
    expect(p.broadcast, AppColors.dark.warning);
    expect(p.gray, AppColors.dark.textMuted);
    expect(p.liquid, AppColors.dark.liquidTeal);
    expect(p.failure, AppColors.dark.primary);
    expect(p.failure, const Color(0xFFC50909));
    expect(p.success, AppColors.dark.success);
    expect(p.grid, p.foreground.withValues(alpha: .15));
  });

  test('other network accents keep their storyboard colours', () {
    const p = PaymentAnimationPalette.standard;
    expect(p.bitcoin, const Color(0xFFF7931A));
    expect(p.lightning, const Color(0xFFFFD84A));
    expect(p.ark, const Color(0xFF6D9BFF));
    expect(p.boltz, const Color(0xFFB38CFF));
    expect(p.payjoin, const Color(0xFFE86BD8));
    expect(p.tor, const Color(0xFFA07CCC));
  });

  for (final network in [
    BullPaymentNetwork.bitcoin,
    BullPaymentNetwork.appSetup,
  ]) {
    testWidgets('grid is clipped to the corners of an unframed scene '
        '(${network.name})', (tester) async {
      final d = await raster(tester, network: network);
      // Vertical grid lines at x = 24 and x = 48 (+.5); the corners sit at 34.
      expect(pixel(d, 48, 100), 0x000000, reason: 'above the frame');
      expect(pixel(d, 48, 520), 0x000000, reason: 'below the frame');
      expect(pixel(d, 48, 300), isNot(0x000000), reason: 'inside the frame');
      expect(pixel(d, 24, 300), 0x000000, reason: 'left of the corners');
      expect(pixel(d, 312, 300), 0x000000, reason: 'right of the corners');
      // The themed foreground is at 15 % opacity over black.
      final grey = pixel(d, 48, 300) & 0xff;
      expect(grey, inInclusiveRange(0x23, 0x25));
    });
  }

  testWidgets('grid is clipped to the corners of a framed scene', (
    tester,
  ) async {
    final d = await raster(
      tester,
      network: BullPaymentNetwork.bitcoin,
      framed: true,
    );
    // The framed corners sit at 22: the line at x = 24 is inside.
    expect(pixel(d, 24, 100), 0x000000, reason: 'above the frame');
    expect(pixel(d, 24, 300), isNot(0x000000), reason: 'inside the frame');
    expect(pixel(d, 0, 300), 0x000000, reason: 'left of the frame');
    expect(pixel(d, 335, 300), 0x000000, reason: 'right of the frame');
  });

  for (final tilt in [.37, -.37]) {
    testWidgets('liquid fills both bottom corners of the gauge at tilt $tilt', (
      tester,
    ) async {
      final recorder = ui.PictureRecorder();
      PaymentScenes().paint(
        ui.Canvas(recorder),
        const ui.Size(336, 696),
        network: BullPaymentNetwork.liquid,
        phase: BullPaymentPhase.success,
        elapsed: 3,
        time: 1,
        roll: tilt,
        springRoll: tilt,
        palette: PaymentAnimationPalette.standard,
      );
      final picture = recorder.endRecording();
      final d = (await tester.runAsync(() async {
        final image = await picture.toImage(336, 696);
        return image.toByteData();
      }))!;
      // The gauge spans x 160..290, y 190..450; the grid stays under 0x30.
      int brightest(int x0, int x1) {
        var best = 0;
        for (var y = 425; y <= 445; y++) {
          for (var x = x0; x <= x1; x++) {
            final i = (y * 336 + x) * 4;
            if (d.getUint8(i) > best) best = d.getUint8(i);
          }
        }
        return best;
      }

      expect(brightest(165, 185), greaterThan(0x60), reason: 'bottom left');
      expect(brightest(265, 285), greaterThan(0x60), reason: 'bottom right');
    });
  }
}
