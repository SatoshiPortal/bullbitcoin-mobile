import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/apocalypse_localizations.dart';
import 'apocalypse.dart';

/// Atom mark used for quantum apocalypse status indicators.
class ApocalypseAtomIcon extends StatelessWidget {
  final double size;
  final Color? color;

  const ApocalypseAtomIcon({super.key, this.size = 24, this.color});

  @override
  Widget build(BuildContext context) {
    final resolvedColor =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _AtomPainter(resolvedColor)),
      ),
    );
  }
}

/// Builds the Home header badge while apocalypse mode is active, or null.
class ApocalypseHomeBadgeBuilder extends StatelessWidget {
  final Apocalypse apocalypse;
  final Widget Function(BuildContext context, Widget? badge) builder;

  const ApocalypseHomeBadgeBuilder({
    super.key,
    required this.apocalypse,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ApocalypseState>(
    valueListenable: apocalypse.state,
    builder: (context, state, _) => builder(
      context,
      state.active
          ? BullHeaderBadge(
              icon: const ApocalypseAtomIcon(size: 14),
              label: ApocalypseLocalizations.of(context).apocalypseHomeBadge,
            )
          : null,
    ),
  );
}

class _AtomPainter extends CustomPainter {
  final Color color;
  const _AtomPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7;
    const orbit = Rect.fromLTRB(-10, -4, 10, 4);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.shortestSide / 24)
      ..drawCircle(Offset.zero, 1.7, Paint()..color = color)
      ..drawOval(orbit, stroke)
      ..rotate(math.pi / 3)
      ..drawOval(orbit, stroke)
      ..rotate(math.pi / 3)
      ..drawOval(orbit, stroke)
      ..restore();
  }

  @override
  bool shouldRepaint(covariant _AtomPainter old) => old.color != color;
}
