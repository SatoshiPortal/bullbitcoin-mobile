import 'package:bull_ui/bull_ui.dart'
    show BullQrViewfinder, QrViewfinderController, kQrAssumedPreviewAspectRatio;
import 'package:material_ui/material_ui.dart';

/// Composes the shared QR viewfinder over a caller-owned preview.
class QrScannerSurface extends StatelessWidget {
  final Widget preview;
  final QrViewfinderController controller;
  final double previewAspectRatio;

  const QrScannerSurface({
    super.key,
    required this.preview,
    required this.controller,
    this.previewAspectRatio = kQrAssumedPreviewAspectRatio,
  });

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      preview,
      BullQrViewfinder(
        controller: controller,
        previewAspectRatio: previewAspectRatio,
      ),
    ],
  );
}
