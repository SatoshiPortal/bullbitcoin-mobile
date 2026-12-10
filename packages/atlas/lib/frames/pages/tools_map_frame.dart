import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class ToolsMapFrame extends StatelessWidget {
  const ToolsMapFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => MerchantMapView(
      title: 'Map',
      onBack: () => AtlasLink.back(context),
      map: _OfflineMap(
        land: context.bull.surfaceContainer,
        streets: context.bull.background,
        marker: context.bull.primary,
      ),
      syncing: false,
      merchantList: Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: context.bull.background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(context.bullShapes.sheet),
            ),
            side: BorderSide(color: context.bull.secondaryFixedDim),
          ),
          child: const Padding(
            padding: EdgeInsets.fromLTRB(16, 20, 16, 24),
            child: TextField(
              enabled: false,
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search places',
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A schematic block grid, not a map tile or real merchant location.
class _OfflineMap extends StatelessWidget {
  const _OfflineMap({
    required this.land,
    required this.streets,
    required this.marker,
  });

  final Color land;
  final Color streets;
  final Color marker;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Demo map with three sample places',
    child: SizedBox.expand(
      child: CustomPaint(
        painter: _Blocks(land, streets),
        child: Stack(
          children: [
            for (final alignment in const [
              Alignment(-0.45, -0.35),
              Alignment(0.25, -0.1),
              Alignment(-0.1, 0.3),
            ])
              Align(
                alignment: alignment,
                child: Icon(Icons.place, color: marker),
              ),
          ],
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
