import 'package:bull_ui/bull_ui.dart'
    show BullQrViewfinder, QrViewfinderController, kQrAssumedPreviewAspectRatio;
import 'package:material_ui/material_ui.dart';

/// Composes the shared QR viewfinder over a caller-owned camera preview.
/// Without a preview, it shows the resting pose and inert camera controls.
class QrScannerSurface extends StatefulWidget {
  final Widget? preview;
  final QrViewfinderController? controller;
  final double previewAspectRatio;

  const QrScannerSurface({
    super.key,
    this.preview,
    this.controller,
    this.previewAspectRatio = kQrAssumedPreviewAspectRatio,
  });

  @override
  State<QrScannerSurface> createState() => _QrScannerSurfaceState();
}

class _QrScannerSurfaceState extends State<QrScannerSurface> {
  final _restingViewfinder = QrViewfinderController();

  @override
  void dispose() {
    _restingViewfinder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.preview ?? const _UnavailableCameraControls(),
      TickerMode(
        enabled: widget.preview != null,
        child: BullQrViewfinder(
          controller: widget.controller ?? _restingViewfinder,
          previewAspectRatio: widget.previewAspectRatio,
        ),
      ),
    ],
  );
}

/// Represents the native reader's action strip without mounting the plugin.
class _UnavailableCameraControls extends StatelessWidget {
  // Match the native reader's action strip shape.
  static const _actionRadius = 10.0;

  const _UnavailableCameraControls();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SafeArea(
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_actionRadius),
              child: ColoredBox(
                color: colors.shadow,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final icon in [
                      Icons.flash_off,
                      Icons.photo_library,
                      Icons.switch_camera,
                    ])
                      IconButton(
                        onPressed: null,
                        disabledColor: colors.onPrimaryFixed,
                        icon: Icon(icon),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
