import 'package:bull_ui/bull_ui.dart'
    show BullQrViewfinder, QrViewfinderController, kQrAssumedPreviewAspectRatio;
import 'package:material_ui/material_ui.dart';

/// Composes the shared QR viewfinder over a caller-owned preview.
class QrScannerSurface extends StatefulWidget {
  final Widget preview;
  final QrViewfinderController? controller;
  final double previewAspectRatio;

  const QrScannerSurface({
    super.key,
    required this.preview,
    this.controller,
    this.previewAspectRatio = kQrAssumedPreviewAspectRatio,
  });

  @override
  State<QrScannerSurface> createState() => _QrScannerSurfaceState();
}

class _QrScannerSurfaceState extends State<QrScannerSurface> {
  final _defaultController = QrViewfinderController();

  @override
  void dispose() {
    _defaultController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.preview,
      BullQrViewfinder(
        controller: widget.controller ?? _defaultController,
        previewAspectRatio: widget.previewAspectRatio,
      ),
    ],
  );
}
