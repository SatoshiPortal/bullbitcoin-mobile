import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/bull_typography.dart';
import '../../theme/payment_animation_palette.dart';
import '../payment_scenes.dart';
import '../scene_status.dart';

/// A recovery phrase test that passed. The words on the card are only marks:
/// the phrase itself never comes here.
class BullTestedPhrase extends StatefulWidget {
  /// The translated status and what it means for the user.
  final String status;
  final String description;

  const BullTestedPhrase({
    super.key,
    required this.status,
    required this.description,
  });

  @override
  State<BullTestedPhrase> createState() => _BullTestedPhraseState();
}

class _BullTestedPhraseState extends State<BullTestedPhrase>
    with SingleTickerProviderStateMixin {
  static const _length = 1.6;
  final _elapsed = ValueNotifier(0.0);
  late final Ticker _ticker = createTicker(_tick);
  bool _reduced = false;
  bool _landed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    if (_reduced) {
      _ticker.stop();
      _landed = true;
    } else if (_elapsed.value < _length && !_ticker.isActive) {
      unawaited(_ticker.start());
    }
  }

  void _tick(Duration elapsed) {
    _elapsed.value = elapsed.inMicroseconds / 1e6;
    if (!_landed && _elapsed.value >= phraseTestLandsAt) {
      unawaited(HapticFeedback.mediumImpact());
      setState(() => _landed = true);
    }
    if (_elapsed.value >= _length) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _elapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<PaymentAnimationPalette>() ??
        PaymentAnimationPalette.standard;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: RepaintBoundary(
            child: AspectRatio(
              aspectRatio: 336 / 302,
              child: CustomPaint(
                painter: _PhraseTestPainter(_elapsed, _reduced, palette),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        // Keeps its place, so that nothing moves when it appears.
        Visibility(
          visible: _landed,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              SceneStatus(widget.status, color: palette.success),
              Text(
                widget.description,
                style: context.bullType.body.copyWith(
                  color: palette.foreground,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhraseTestPainter extends CustomPainter {
  final ValueNotifier<double> elapsed;
  final bool still;
  final PaymentAnimationPalette palette;

  _PhraseTestPainter(this.elapsed, this.still, this.palette)
    : super(repaint: elapsed);

  @override
  void paint(Canvas canvas, Size size) => paintPhraseTest(
    canvas,
    size,
    elapsed: elapsed.value,
    still: still || elapsed.value >= _BullTestedPhraseState._length,
    palette: palette,
  );

  @override
  bool shouldRepaint(_PhraseTestPainter old) =>
      old.still != still || old.palette != palette;
}
