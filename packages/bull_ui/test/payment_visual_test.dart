import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/animations/payment_scenes.dart'
    show PaymentScenes, debugSetupGeometry;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';

Future<ByteData> raster(
  WidgetTester tester, {
  required BullPaymentNetwork network,
  bool framed = false,
  BullAppSetupScene? setup,
  BullPaymentPhase phase = BullPaymentPhase.sending,
  double elapsed = 1,
  double? sentElapsed,
}) async {
  final recorder = ui.PictureRecorder();
  PaymentScenes().paint(
    ui.Canvas(recorder),
    const ui.Size(336, 696),
    network: network,
    phase: phase,
    elapsed: elapsed,
    time: elapsed,
    roll: 0,
    springRoll: 0,
    palette: PaymentAnimationPalette.standard,
    framed: framed,
    sentElapsed: sentElapsed,
    setup: network == BullPaymentNetwork.appSetup
        ? setup ?? BullAppSetupScene(owners: const [], phases: const [])
        : null,
  );
  final picture = recorder.endRecording();
  final data = await tester.runAsync(() async {
    final image = await picture.toImage(336, 696);
    try {
      return await image.toByteData();
    } finally {
      image.dispose();
      picture.dispose();
    }
  });
  return data!;
}

int pixel(ByteData d, int x, int y) {
  final i = (y * 336 + x) * 4;
  return (d.getUint8(i) << 16) | (d.getUint8(i + 1) << 8) | d.getUint8(i + 2);
}

void main() {
  testWidgets('an empty setup shows the decorative arch only on success', (
    tester,
  ) async {
    final setup = BullAppSetupScene(owners: const [], phases: const []);
    Future<ByteData> frame(BullPaymentPhase phase) => raster(
      tester,
      network: BullPaymentNetwork.appSetup,
      setup: setup,
      phase: phase,
      elapsed: 3,
    );
    final preparing = await frame(BullPaymentPhase.sending);
    final failed = await frame(BullPaymentPhase.failed);
    final ready = await frame(BullPaymentPhase.success);
    final complete = await raster(
      tester,
      network: BullPaymentNetwork.appSetup,
      phase: BullPaymentPhase.success,
      elapsed: 3,
      setup: BullAppSetupScene(
        owners: [
          for (var i = 0; i < 12; i++)
            BullSetupOwner(
              id: '$i',
              label: '$i',
              state: BullSetupOwnerState.admitted,
            ),
        ],
        phases: const [],
      ),
    );
    expect(
      listEquals(ready.buffer.asUint8List(), complete.buffer.asUint8List()),
      isTrue,
    );
    for (final (x, y) in [(168, 217), (59, 413), (277, 413)]) {
      expect(pixel(preparing, x, y) & 0xff, lessThan(90));
      expect(pixel(failed, x, y) & 0xff, lessThan(90));
      expect(pixel(ready, x, y) & 0xff, greaterThan(220));
    }
    expect(setup.owners, isEmpty);
  });

  testWidgets(
    'Ready lights both sides from the crown and ends on a solid pendulum',
    (tester) async {
      final setup = BullAppSetupScene(
        owners: [
          for (var i = 0; i < 12; i++)
            BullSetupOwner(
              id: '$i',
              label: '$i',
              state: BullSetupOwnerState.admitted,
            ),
        ],
        phases: const [
          BullSetupPhase(
            label: 'Finalizing',
            state: BullSetupPhaseState.active,
            indeterminate: true,
          ),
        ],
      );
      Future<ByteData> frame(double elapsed) => raster(
        tester,
        network: BullPaymentNetwork.appSetup,
        setup: setup,
        phase: BullPaymentPhase.success,
        elapsed: elapsed,
      );
      // Sample inside the faces in the painter's 336 × 696 coordinate system.
      int light(ByteData d, int x, int y) => pixel(d, x, y) & 0xff;
      final crown = await frame(.465);
      for (final x in [141, 168, 198]) {
        expect(light(crown, x, 217), greaterThan(210));
      }
      for (final x in [117, 226]) {
        expect(light(crown, x, 230), lessThan(45));
      }
      final pillars = await frame(1.005);
      final settled = await frame(1.335);
      for (final x in [59, 277]) {
        expect(light(pillars, x, 308), greaterThan(220));
        expect(light(pillars, x, 350), greaterThan(220));
        expect(light(pillars, x, 413), lessThan(50));
        expect(light(settled, x, 322), lessThan(110));
        expect(light(settled, x, 413), greaterThan(220));
      }
      // The cord swings through the pillar fill, then centres before the pulse.
      expect(light(pillars, 168, 300), lessThan(80));
      expect(light(settled, 168, 300), greaterThan(100));
      expect(light(settled, 168, 322), lessThan(40));
      final peak = await frame(1.44);
      final held = await frame(1.95);
      expect(light(peak, 179, 322), greaterThan(light(held, 179, 322) + 25));
      expect(light(held, 168, 322), greaterThan(220));
      expect(debugSetupGeometry, isNotNull);
      expect(debugSetupGeometry?.badge, isNull);
    },
  );

  test('palette uses the theme colours', () {
    const p = PaymentAnimationPalette.standard;
    expect(p.background, AppColors.dark.background);
    expect(p.background, const Color(0xFF000000));
    expect(p.foreground, AppColors.dark.text);
    expect(p.broadcast, AppColors.dark.warning);
    expect(p.gray, AppColors.dark.textMuted);
    expect(p.liquid, AppColors.dark.liquidTeal);
    expect(p.failure, AppColors.dark.error);
    expect(p.success, AppColors.dark.success);
    expect(p.grid, p.foreground.withValues(alpha: .15));
  });

  test('other network accents keep their storyboard colours', () {
    const p = PaymentAnimationPalette.standard;
    expect(p.bitcoin, const Color(0xFFF7931A));
    expect(p.lightning, const Color(0xFFFFD84A));
    expect(p.ark, const Color(0xFF6D9BFF));
    expect(p.boltz, const Color(0xFFB38CFF));
    expect(p.payjoin, const Color(0xFF9BE3FF));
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

  testWidgets('liquid turns teal once sent, and only then', (tester) async {
    Future<int> tealest({double? sentElapsed}) async {
      final d = await raster(
        tester,
        network: BullPaymentNetwork.liquid,
        elapsed: 3,
        sentElapsed: sentElapsed,
      );
      var best = 0;
      for (var y = 400; y <= 445; y++) {
        for (var x = 170; x <= 280; x++) {
          final i = (y * 336 + x) * 4;
          best = math.max(best, d.getUint8(i + 1) - d.getUint8(i));
        }
      }
      return best;
    }

    expect(await tealest(), lessThan(0x10));
    expect(await tealest(sentElapsed: 3), greaterThan(0x30));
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
        try {
          return await image.toByteData();
        } finally {
          image.dispose();
          picture.dispose();
        }
      }))!;
      // The gauge spans x 160..290, y 190..450; the grid stays under 0x30.
      int brightest(int x0, int x1) {
        var best = 0;
        for (var y = 425; y <= 445; y++) {
          for (var x = x0; x <= x1; x++) {
            // The confirmed liquid is teal: its green channel is the bright one.
            final i = (y * 336 + x) * 4 + 1;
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
