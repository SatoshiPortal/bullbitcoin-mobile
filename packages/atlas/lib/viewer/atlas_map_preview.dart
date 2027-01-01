import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Stands in for the native map surface without loading map tiles.
///
/// The atlas compiles for the browser, so it never mounts the app's map
/// plugin. This draws a block grid in theme colors, not a real map tile or
/// merchant location.
class AtlasMapPreview extends StatelessWidget {
  const AtlasMapPreview({super.key});

  static const _places = [
    Alignment(-0.45, -0.35),
    Alignment(0.25, -0.1),
    Alignment(-0.1, 0.3),
  ];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.expand(
      child: CustomPaint(
        painter: _Blocks(
          context.bull.surfaceContainer,
          context.bull.background,
        ),
        child: Stack(
          children: [
            for (final alignment in _places)
              Align(
                alignment: alignment,
                child: Icon(Icons.place, color: context.bull.primary),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Stands in for the merchant panel, which the app builds from live map state.
class AtlasMerchantSheetPreview extends StatefulWidget {
  const AtlasMerchantSheetPreview({super.key});

  @override
  State<AtlasMerchantSheetPreview> createState() =>
      _AtlasMerchantSheetPreviewState();
}

class _AtlasMerchantSheetPreviewState extends State<AtlasMerchantSheetPreview> {
  String _query = '';

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: Material(
      color: context.bull.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(context.bullShapes.sheet),
        ),
        side: BorderSide(color: context.bull.secondaryFixedDim),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        child: BullSearchBar(
          value: _query,
          hint: BullUiLocalizations.of(context).merchantMapSearchHint,
          clearTooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
          onChanged: (value) => setState(() => _query = value),
          onCleared: () => setState(() => _query = ''),
        ),
      ),
    ),
  );
}

class _Blocks extends CustomPainter {
  const _Blocks(this.land, this.streets);

  final Color land;
  final Color streets;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = land);
    final street = Paint()
      ..color = streets
      ..strokeWidth = 5;
    for (var step = -4; step <= 12; step++) {
      final offset = step * 55.0;
      canvas.drawLine(
        Offset(offset, 0),
        Offset(offset - 220, size.height),
        street,
      );
      canvas.drawLine(
        Offset(0, offset),
        Offset(size.width, offset + 120),
        street,
      );
    }
  }

  @override
  bool shouldRepaint(_Blocks oldDelegate) =>
      oldDelegate.land != land || oldDelegate.streets != streets;
}
