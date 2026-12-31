import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bull_ui/generated/l10n/bull_ui_localizations_en.dart' as en;
import 'package:bull_ui/src/animations/bull_payment_progress.dart';
import 'package:bull_ui/src/animations/payment_scenes.dart';
import 'package:bull_ui/src/theme/payment_animation_palette.dart';
import 'package:flutter_test/flutter_test.dart';

BullExchangeScene _scene(
  BullExchangeKind kind,
  BullExchangeWallet? wallet, {
  bool lightning = false,
}) {
  final legs = switch (kind) {
    BullExchangeKind.buy => [
      BullExchangeLeg.payin,
      BullExchangeLeg.seal,
      if (!lightning) BullExchangeLeg.seal,
      BullExchangeLeg.payout,
    ],
    _ => [
      BullExchangeLeg.payin,
      if (!lightning) BullExchangeLeg.payin,
      BullExchangeLeg.seal,
      BullExchangeLeg.payout,
    ],
  };
  return BullExchangeScene(kind: kind, wallet: wallet, legs: legs);
}

BullPaymentProgress _progress(
  BullExchangeScene scene, {
  int completed = 1,
  int? failedAt,
  BullPaymentStepState state = BullPaymentStepState.active,
  BullPaymentRefund? refund,
}) => BullPaymentProgress(
  steps: [for (var i = 0; i < scene.legs.length; i++) 'step $i'],
  completed: completed,
  failedAt: failedAt,
  currentState: state,
  refund: refund,
  exchange: scene,
);

Future<Uint8List> _paint(
  BullPaymentProgress progress,
  BullPaymentPhase phase, {
  bool incoming = false,
  double elapsed = 3,
  double? sentElapsed,
  bool reduced = false,
  ui.Image? mark,
}) async {
  final recorder = ui.PictureRecorder();
  PaymentScenes().paint(
    ui.Canvas(recorder),
    const ui.Size(336, 696),
    network: BullPaymentNetwork.exchange,
    direction: incoming
        ? BullPaymentDirection.incoming
        : BullPaymentDirection.outgoing,
    phase: phase,
    elapsed: elapsed,
    time: reduced ? 0 : 1.3,
    roll: 0,
    springRoll: 0,
    palette: PaymentAnimationPalette.standard,
    stepCount: progress.total,
    completed: progress.completed,
    failedAt: progress.failedAt,
    refund: progress.refund,
    currentState: progress.currentState,
    exchange: progress.exchange,
    exchangeMark: mark,
    text: PaymentSceneText(
      steps: progress.steps,
      ends: const ['SOURCE', 'DESTINATION'],
    ),
    reduced: reduced,
    sentElapsed: sentElapsed,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(336, 696);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  picture.dispose();
  if (bytes == null) throw StateError('Could not read scene pixels');
  return bytes.buffer.asUint8List();
}

/// Pixels of the scene frame whose colour is exactly [color] (ARGB).
int _count(Uint8List bytes, ui.Color color) {
  final r = (color.r * 255).round(),
      g = (color.g * 255).round(),
      b = (color.b * 255).round();
  var count = 0;
  for (var i = 0; i < bytes.length; i += 4) {
    if (bytes[i] == r && bytes[i + 1] == g && bytes[i + 2] == b) count++;
  }
  return count;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'an expired order is stopped by a clock, not the failure square',
    () async {
      const wallet = BullExchangeWallet.bitcoin;
      final scene = _scene(BullExchangeKind.sell, wallet);
      final expired = BullExchangeScene(
        kind: scene.kind,
        wallet: wallet,
        legs: scene.legs,
        expired: true,
      );
      expect(expired, isNot(scene));
      final failed = await _paint(
        _progress(scene, completed: 0, failedAt: 0),
        BullPaymentPhase.failed,
      );
      for (final reduced in [false, true]) {
        final stopped = await _paint(
          _progress(expired, completed: 0, failedAt: 0),
          BullPaymentPhase.failed,
          reduced: reduced,
        );
        expect(stopped, isNot(failed));
        expect(
          _count(stopped, PaymentAnimationPalette.standard.failure),
          greaterThan(0),
        );
      }
    },
  );

  group('painter smoke', () {
    for (final kind in BullExchangeKind.values) {
      for (final wallet in [...BullExchangeWallet.values, null]) {
        if (wallet == null &&
            (kind == BullExchangeKind.buy ||
                kind == BullExchangeKind.orderSwap)) {
          continue;
        }
        final lightning = wallet == BullExchangeWallet.lightning;
        test('${kind.name} ${wallet?.name}: every state paints', () async {
          final scene = _scene(kind, wallet, lightning: lightning);
          final last = scene.legs.length;
          final states = <(BullPaymentPhase, BullPaymentProgress)>[
            (BullPaymentPhase.initiated, _progress(scene, completed: 0)),
            for (var i = 0; i < last; i++) ...[
              (BullPaymentPhase.sending, _progress(scene, completed: i)),
              (
                BullPaymentPhase.sending,
                _progress(
                  scene,
                  completed: i,
                  state: BullPaymentStepState.broadcast,
                ),
              ),
              (
                BullPaymentPhase.sending,
                _progress(
                  scene,
                  completed: i,
                  state: BullPaymentStepState.held,
                ),
              ),
              if (i > 0)
                (
                  BullPaymentPhase.failed,
                  _progress(scene, completed: i, failedAt: i),
                ),
            ],
            (BullPaymentPhase.success, _progress(scene, completed: last)),
            (
              BullPaymentPhase.failed,
              _progress(
                scene,
                completed: 1,
                failedAt: 1,
                refund: BullPaymentRefund.available,
              ),
            ),
            (
              BullPaymentPhase.failed,
              _progress(
                scene,
                completed: 1,
                failedAt: 1,
                refund: BullPaymentRefund.done,
              ),
            ),
          ];
          for (final (phase, progress) in states) {
            for (final incoming in [false, true]) {
              final bytes = await _paint(progress, phase, incoming: incoming);
              expect(bytes, isNotEmpty);
            }
          }
          // Reduced motion paints the still pose.
          await _paint(
            _progress(scene, completed: 1),
            BullPaymentPhase.sending,
            reduced: true,
          );
        });
      }
    }

    test('a scene without exchange details paints only the chrome', () async {
      final recorder = ui.PictureRecorder();
      PaymentScenes().paint(
        ui.Canvas(recorder),
        const ui.Size(336, 696),
        network: BullPaymentNetwork.exchange,
        phase: BullPaymentPhase.sending,
        elapsed: 1,
        time: 1,
        roll: 0,
        springRoll: 0,
        palette: PaymentAnimationPalette.standard,
      );
      recorder.endRecording().dispose();
    });

    test('the Bull logo is drawn when it is loaded', () async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
        const ui.Rect.fromLTWH(0, 0, 10, 12),
        ui.Paint()..color = const ui.Color(0xffffffff),
      );
      final mark = await recorder.endRecording().toImage(10, 12);
      final scene = _scene(BullExchangeKind.buy, BullExchangeWallet.bitcoin);
      final progress = _progress(scene, completed: 2);
      final without = await _paint(
        progress,
        BullPaymentPhase.sending,
        incoming: true,
        reduced: true,
      );
      final withMark = await _paint(
        progress,
        BullPaymentPhase.sending,
        incoming: true,
        reduced: true,
        mark: mark,
      );
      expect(withMark, isNot(without));
      mark.dispose();
    });
  });

  group('colours', () {
    test(
      'a failed leg and the seal are the failure colour, never other',
      () async {
        final scene = _scene(BullExchangeKind.sell, BullExchangeWallet.bitcoin);
        final failed = await _paint(
          _progress(scene, completed: 2, failedAt: 2),
          BullPaymentPhase.failed,
          reduced: true,
        );
        final ok = await _paint(
          _progress(scene, completed: 2),
          BullPaymentPhase.sending,
          reduced: true,
        );
        final red = PaymentAnimationPalette.standard.failure;
        expect(_count(failed, red), greaterThan(_count(ok, red)));
      },
    );

    test("green marks the user's own part, then the payout", () async {
      final scene = _scene(
        BullExchangeKind.pay,
        BullExchangeWallet.lightning,
        lightning: true,
      );
      Future<int> green(int completed, BullPaymentPhase phase) async => _count(
        await _paint(
          _progress(scene, completed: completed),
          phase,
          reduced: true,
        ),
        PaymentAnimationPalette.standard.success,
      );
      expect(await green(0, BullPaymentPhase.sending), 0);
      final own = await green(1, BullPaymentPhase.sending);
      expect(own, greaterThan(0));
      // One more status, and no result stamped over the drawing.
      expect(await green(3, BullPaymentPhase.success), own * 2);
    });

    test('the money strikes the seal once, when it goes in', () async {
      final scene = _scene(BullExchangeKind.buy, BullExchangeWallet.bitcoin);
      Future<Uint8List> at(double? sentElapsed) => _paint(
        _progress(scene, completed: 1),
        BullPaymentPhase.sending,
        incoming: true,
        sentElapsed: sentElapsed,
      );
      final settled = await at(null);
      expect(await at(.5), isNot(settled));
      expect(await at(10), settled);
    });
  });

  group('captions', () {
    final l10n = en.BullUiLocalizationsEn();

    PaymentSceneText resolve(BullExchangeScene scene) =>
        PaymentSceneText.resolve(
          l10n,
          network: BullPaymentNetwork.exchange,
          phase: BullPaymentPhase.sending,
          direction: BullPaymentDirection.outgoing,
          exchange: scene,
        );

    test('the descriptor reads EXCHANGE', () {
      expect(
        resolve(_scene(BullExchangeKind.buy, BullExchangeWallet.bitcoin))
            .descriptor,
        'EXCHANGE',
      );
    });

    test('the ends follow the order kind, source first', () {
      expect(
        resolve(_scene(BullExchangeKind.buy, BullExchangeWallet.bitcoin)).ends,
        ['FIAT BALANCE', 'BITCOIN WALLET'],
      );
      expect(
        resolve(
          _scene(
            BullExchangeKind.sell,
            BullExchangeWallet.lightning,
            lightning: true,
          ),
        ).ends,
        ['LIGHTNING WALLET', 'FIAT BALANCE'],
      );
      expect(
        resolve(_scene(BullExchangeKind.pay, BullExchangeWallet.liquid)).ends,
        ['LIQUID WALLET', 'RECIPIENT'],
      );
      expect(resolve(_scene(BullExchangeKind.pay, null)).ends, [
        'FIAT BALANCE',
        'RECIPIENT',
      ]);
      expect(
        resolve(
          BullExchangeScene(
            kind: BullExchangeKind.pay,
            wallet: null,
            fiatBalance: false,
            legs: const [
              BullExchangeLeg.payin,
              BullExchangeLeg.seal,
              BullExchangeLeg.payout,
            ],
          ),
        ).ends,
        ['BANK', 'RECIPIENT'],
      );
      expect(
        resolve(_scene(BullExchangeKind.orderSwap, BullExchangeWallet.liquid))
            .ends,
        ['YOUR WALLET', 'LIQUID'],
      );
    });
  });

  group('model', () {
    test("the money is in once the user's own statuses are done", () {
      final buy = _scene(BullExchangeKind.buy, BullExchangeWallet.bitcoin);
      expect(_progress(buy, completed: 0).isPaidIn, isFalse);
      expect(_progress(buy, completed: 1).isPaidIn, isTrue);
      final sell = _scene(BullExchangeKind.sell, BullExchangeWallet.bitcoin);
      expect(_progress(sell, completed: 1).isPaidIn, isFalse);
      expect(_progress(sell, completed: 2).isPaidIn, isTrue);
      expect(_progress(sell, completed: 3, failedAt: 3).isPaidIn, isFalse);
    });

    test('an exchange scene needs one leg per step', () {
      final scene = _scene(BullExchangeKind.sell, BullExchangeWallet.bitcoin);
      expect(
        () => BullPaymentProgress(
          steps: const ['a', 'b'],
          completed: 0,
          exchange: scene,
        ),
        throwsAssertionError,
      );
    });

    test('scenes compare by value', () {
      expect(
        _scene(BullExchangeKind.buy, BullExchangeWallet.bitcoin),
        _scene(BullExchangeKind.buy, BullExchangeWallet.bitcoin),
      );
      expect(
        _scene(BullExchangeKind.buy, BullExchangeWallet.bitcoin),
        isNot(_scene(BullExchangeKind.buy, BullExchangeWallet.liquid)),
      );
    });
  });
}
