part of 'price_chart_content.dart';

class _PriceDisplay extends StatelessWidget {
  const _PriceDisplay({
    required this.price,
    required this.date,
    required this.currency,
    required this.currencyFlag,
    required this.currencyLabel,
    required this.currencies,
    required this.onCurrencyChanged,
    required this.foregroundColor,
  });

  final String price;
  final String date;
  final String currency;
  final String currencyFlag;
  final String currencyLabel;
  final List<BullPickerItem<String>> currencies;
  final ValueChanged<String> onCurrencyChanged;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return BullPickerMenu<String>(
      tooltip: currencyLabel,
      value: currency,
      items: currencies,
      onChanged: (picked) {
        if (picked == currency) return;
        onCurrencyChanged(picked);
      },
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              vertical: 8.0,
              horizontal: 16.0,
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  currencyFlag,
                  style: context.bullType.subtitle
                      .copyWith(fontWeight: FontWeight.w400)
                      .copyWith(color: foregroundColor),
                ),
                const Gap(6),
                BullText(
                  currency,
                  style: context.bullType.body.copyWith(
                    color: foregroundColor.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          const Gap(4),
          Center(
            child: BullText(
              price,
              style: context.bullType.headline.copyWith(color: foregroundColor),
              textAlign: TextAlign.center,
            ),
          ),
          const Gap(4),
          Center(
            child: BullText(
              date,
              style: context.bullType.label
                  .copyWith(fontWeight: FontWeight.w400)
                  .copyWith(color: foregroundColor.withValues(alpha: 0.6)),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _Chart extends StatefulWidget {
  const _Chart({
    required this.prices,
    required this.dates,
    required this.semanticLabel,
    required this.foregroundColor,
    required this.selectionColor,
    required this.selectedIndex,
    required this.onTap,
  });

  final List<double> prices;
  final List<String> dates;
  final String semanticLabel;
  final Color foregroundColor;
  final Color selectionColor;
  final int? selectedIndex;
  final ValueChanged<int> onTap;

  @override
  State<_Chart> createState() => _ChartState();
}

class _ChartState extends State<_Chart> with TickerProviderStateMixin {
  int? _touchedIndex;
  late AnimationController _lineAnimationController;
  late Animation<double> _lineAnimation;
  late AnimationController _pulseAnimationController;
  late Animation<double> _pulseAnimation;
  late final Listenable _chartAnimations;

  @override
  void initState() {
    super.initState();
    _lineAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _lineAnimation = CurvedAnimation(
      parent: _lineAnimationController,
      curve: Curves.easeInOutCubic,
    );
    _lineAnimationController.forward();

    _pulseAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _pulseAnimation =
        TweenSequence<double>([
          TweenSequenceItem(tween: Tween(begin: 0.8, end: 1.2), weight: 1),
          TweenSequenceItem(tween: Tween(begin: 1.2, end: 1.0), weight: 1),
        ]).animate(
          CurvedAnimation(
            parent: _pulseAnimationController,
            curve: Curves.easeInOut,
          ),
        );
    _pulseAnimationController.forward();

    _chartAnimations = Listenable.merge([_lineAnimation, _pulseAnimation]);
  }

  @override
  void dispose() {
    _lineAnimationController.dispose();
    _pulseAnimationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prices = widget.prices;
    if (prices.isEmpty) return const SizedBox.shrink();
    final minPrice = prices.reduce(math.min);
    final maxPrice = prices.reduce(math.max);
    final priceRange = maxPrice - minPrice;
    final padding = priceRange * 0.1;

    final displayIndex =
        (widget.selectedIndex ?? _touchedIndex ?? prices.length - 1)
            .clamp(0, prices.length - 1)
            .toInt();

    return Semantics(
      container: true,
      label: widget.semanticLabel,
      slider: prices.length > 1,
      value: widget.dates[displayIndex],
      increasedValue: displayIndex < prices.length - 1
          ? widget.dates[displayIndex + 1]
          : null,
      decreasedValue: displayIndex > 0 ? widget.dates[displayIndex - 1] : null,
      onIncrease: displayIndex < prices.length - 1
          ? () => _select(displayIndex + 1)
          : null,
      onDecrease: displayIndex > 0 ? () => _select(displayIndex - 1) : null,
      child: GestureDetector(
        excludeFromSemantics: true,
        onHorizontalDragUpdate: (details) {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null) return;

          final localPosition = box.globalToLocal(details.globalPosition);
          final width = box.size.width;
          final index = ((localPosition.dx / width) * prices.length)
              .clamp(0, prices.length - 1)
              .toInt();

          if (index != _touchedIndex) {
            _select(index);
          }
        },
        onTapDown: (details) {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null) return;

          final localPosition = box.globalToLocal(details.globalPosition);
          final width = box.size.width;
          final index = ((localPosition.dx / width) * prices.length)
              .clamp(0, prices.length - 1)
              .toInt();

          _select(index);
        },
        child: CustomPaint(
          size: Size.infinite,
          painter: _ChartPainter(
            prices: prices,
            minPrice: minPrice - padding,
            maxPrice: maxPrice + padding,
            lineColor: widget.foregroundColor,
            selectedIndex: displayIndex,
            lineAnimation: _lineAnimation,
            pulseAnimation: _pulseAnimation,
            repaint: _chartAnimations,
            dotColor: widget.selectionColor,
            borderColor: widget.foregroundColor,
          ),
        ),
      ),
    );
  }

  void _select(int index) {
    setState(() {
      _touchedIndex = index;
    });
    widget.onTap(index);
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.prices,
    required this.minPrice,
    required this.maxPrice,
    required this.lineColor,
    this.selectedIndex,
    required this.lineAnimation,
    required this.pulseAnimation,
    required Listenable repaint,
    required this.dotColor,
    required this.borderColor,
  }) : super(repaint: repaint);

  final List<double> prices;
  final double minPrice;
  final double maxPrice;
  final Color lineColor;
  final int? selectedIndex;
  final Animation<double> lineAnimation;
  final Animation<double> pulseAnimation;
  final Color dotColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (prices.isEmpty) return;

    final priceRange = maxPrice - minPrice;
    // One point, or all prices equal: nothing to divide by. The point goes at
    // the left, the flat line in the middle.
    final stepX = prices.length > 1 ? size.width / (prices.length - 1) : 0.0;
    double heightOf(double price) {
      final normalizedPrice = priceRange > 0
          ? (price - minPrice) / priceRange
          : 0.5;
      return size.height - (normalizedPrice * size.height);
    }

    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.1
      ..style = PaintingStyle.stroke;

    final shadowPaint = Paint()
      ..color = lineColor.withValues(alpha: 0.15)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    final path = Path();
    final visibleCount = (prices.length * lineAnimation.value).ceil();
    final startIndex = (prices.length - visibleCount).clamp(
      0,
      prices.length - 1,
    );

    final points = <Offset>[];
    for (var i = 0; i < prices.length; i++) {
      final double y;
      if (i >= startIndex) {
        y = heightOf(prices[i]);
      } else if (startIndex > 0) {
        y = heightOf(prices[startIndex]);
      } else {
        y = heightOf(prices.last);
      }

      final x = i * stepX;
      if (i >= startIndex) {
        points.add(Offset(x, y));
      }
    }

    if (points.isEmpty) return;

    path.moveTo(points.first.dx, points.first.dy);

    if (points.length == 1) {
      path.lineTo(points.first.dx, points.first.dy);
    } else if (points.length == 2) {
      path.lineTo(points.last.dx, points.last.dy);
    } else {
      for (var i = 0; i < points.length - 1; i++) {
        final p0 = i > 0 ? points[i - 1] : points[i];
        final p1 = points[i];
        final p2 = points[i + 1];
        final p3 = i < points.length - 2 ? points[i + 2] : p2;

        final cp1x = p1.dx + (p2.dx - p0.dx) / 6;
        final cp1y = p1.dy + (p2.dy - p0.dy) / 6;
        final cp2x = p2.dx - (p3.dx - p1.dx) / 6;
        final cp2y = p2.dy - (p3.dy - p1.dy) / 6;

        path.cubicTo(cp1x, cp1y, cp2x, cp2y, p2.dx, p2.dy);
      }
    }

    canvas.drawPath(path, shadowPaint);
    canvas.drawPath(path, paint);

    final index = selectedIndex;
    if (index != null && index >= 0 && index < prices.length) {
      final x = index * stepX;
      final y = heightOf(prices[index]);

      final dotRadius = 6.0 * pulseAnimation.value;
      final glowRadius = dotRadius + 4;

      final glowPaint = Paint()
        ..color = dotColor.withValues(alpha: 0.2)
        ..style = PaintingStyle.fill
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);

      canvas.drawCircle(Offset(x, y), glowRadius, glowPaint);

      final dotPaint = Paint()
        ..color = dotColor
        ..style = PaintingStyle.fill;

      canvas.drawCircle(Offset(x, y), dotRadius, dotPaint);

      final borderPaint = Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;

      canvas.drawCircle(Offset(x, y), dotRadius, borderPaint);
    }
  }

  @override
  bool shouldRepaint(_ChartPainter oldDelegate) {
    if (oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.dotColor != dotColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.minPrice != minPrice ||
        oldDelegate.maxPrice != maxPrice) {
      return true;
    }

    final oldPrices = oldDelegate.prices;
    if (identical(oldPrices, prices)) return false;
    if (oldPrices.length != prices.length) return true;
    for (var i = 0; i < prices.length; i++) {
      if (oldPrices[i] != prices[i]) return true;
    }
    return false;
  }
}
