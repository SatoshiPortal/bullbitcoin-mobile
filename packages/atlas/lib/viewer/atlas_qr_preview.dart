import 'package:bull_ui/bull_ui.dart' show QrViewfinderController;
import 'package:bull_ui/pages.dart' show QrScannerSurface;
import 'package:material_ui/material_ui.dart';

/// Owns the presentation controller without opening a camera.
class AtlasQrPreview extends StatefulWidget {
  final Widget preview;

  const AtlasQrPreview({required this.preview, super.key});

  @override
  State<AtlasQrPreview> createState() => _AtlasQrPreviewState();
}

class _AtlasQrPreviewState extends State<AtlasQrPreview> {
  final _controller = QrViewfinderController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      QrScannerSurface(controller: _controller, preview: widget.preview);
}
