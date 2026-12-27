import 'dart:async';

import 'package:signers/signers.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullInlineIconButton,
        BullQrViewfinder,
        BullShapesX,
        BullThemeX,
        BullTypographyX,
        QrViewfinderController,
        kQrAcquireDuration,
        kQrActionButtonSize,
        kQrActionStripPadding,
        kQrAssumedPreviewAspectRatio,
        qrScanAreaForPreview;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_zxing/scanner.dart';
import 'package:image_picker/image_picker.dart';

import 'package:scanning_pages/scanning_pages.dart';

class QrScannerWidget extends StatefulWidget {
  final void Function(String data) onScanned;
  final Duration scanDelay;

  const QrScannerWidget({
    super.key,
    required this.onScanned,
    this.scanDelay = const Duration(milliseconds: 1000),
  });

  @override
  State<QrScannerWidget> createState() => _ScannerState();
}

class _ScannerState extends State<QrScannerWidget> {
  final UrQrReader _urReader = UrQrReader();
  final _scanner = ScannerController(
    resolution: CameraResolution.hd,
    options: const ReaderOptions.camera().copyWith(tryInvert: true),
    detection: DetectionMode.continuous,
    maxBarcodes: 1,
    autoZoom: false,
  );
  final _clock = Stopwatch()..start();
  late final QrViewfinderController _viewfinder = QrViewfinderController(
    onGreen: _haptic,
  );
  late final AppLifecycleListener _lifecycle;
  bool _foreground = false;
  bool _shown = false;
  bool _pickingImage = false;
  bool _acceptGalleryCapture = false;
  Completer<void>? _galleryResume;
  ScanWindow? _pendingWindow;
  Duration? _lastCameraCapture;
  Timer? _deliveryTimer;

  /// True from the moment a code is accepted until it has been handed over.
  /// Scans that arrive in between are ignored.
  bool _acquiring = false;
  String _progressText = '';

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycleChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    if (!_shown) _cancelAcquisition();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _deliveryTimer?.cancel();
    _galleryResume?.complete();
    _scanner.dispose();
    _clock.stop();
    _viewfinder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        BarcodeScanner(
          controller: _scanner,
          onDetect: _onDetect,
          tapToFocus: false,
          overlayBuilder: (_, _) => const SizedBox.shrink(),
          foregroundBuilder: _buildScannerForeground,
          placeholderBuilder: _buildCameraBackground,
          errorBuilder: (context, _) => _buildCameraBackground(context),
        ),

        // UR Progress Display
        if (_progressText.isNotEmpty)
          Positioned(
            bottom: 100,
            left: 16,
            right: 16,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.bull.secondary,
                borderRadius: BorderRadius.circular(context.bullShapes.card),
              ),
              child: Text(
                _progressText,
                style: context.bullType.label.copyWith(
                  fontWeight: FontWeight.w400,
                  color: context.bull.onSecondary,
                ),
                textAlign: .center,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCameraBackground(BuildContext context) =>
      ColoredBox(color: context.bull.onSurfaceFixed);

  Widget _buildScannerForeground(BuildContext context, ScannerLayout layout) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final viewport = constraints.biggest;
          if (!viewport.isFinite || viewport.isEmpty) {
            return const SizedBox.shrink();
          }
          final preview = layout.state.previewSize;
          final scanArea = qrScanAreaForPreview(
            viewport: viewport,
            previewSize: preview != null && !preview.isEmpty
                ? preview
                : const Size(kQrAssumedPreviewAspectRatio, 1),
          );
          _updateScanWindow(scanArea, viewport);
          return Stack(
            fit: StackFit.expand,
            children: [
              BullQrViewfinder(controller: _viewfinder, scanArea: scanArea),
              _buildControls(context, layout.state),
            ],
          );
        },
      );

  Widget _buildControls(BuildContext context, ScannerState state) {
    final labels = ScanningLocalizations.of(context);
    final foreground = context.bull.surfaceFixed;
    final torchOn = state.torch == TorchState.on;
    Widget action(IconData icon, String label, VoidCallback? onPressed) =>
        SizedBox.square(
          dimension: kQrActionButtonSize,
          child: BullInlineIconButton(
            icon: Icon(icon),
            tooltip: label,
            onPressed: onPressed,
            foregroundColor: foreground,
          ),
        );

    return SafeArea(
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.all(kQrActionStripPadding),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(context.bullShapes.card),
            child: ColoredBox(
              color: context.bull.onSurfaceFixed,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.torch != TorchState.unavailable)
                    MergeSemantics(
                      child: Semantics(
                        toggled: torchOn,
                        child: action(
                          torchOn ? Icons.flash_on : Icons.flash_off,
                          labels.qrScanTorch,
                          _scanner.toggleTorch,
                        ),
                      ),
                    ),
                  action(
                    Icons.photo_library,
                    labels.qrScanGallery,
                    _pickingImage ? null : _pickImage,
                  ),
                  action(
                    Icons.switch_camera,
                    labels.qrScanSwitchCamera,
                    state.canSwitchCamera ? _scanner.switchCamera : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _updateScanWindow(Rect scanArea, Size viewport) {
    final window = ScanWindow.fromRect(
      Rect.fromLTRB(
        scanArea.left / viewport.width,
        scanArea.top / viewport.height,
        scanArea.right / viewport.width,
        scanArea.bottom / viewport.height,
      ),
    );
    if (_pendingWindow != null) {
      _pendingWindow = window;
    } else if (window != _scanner.scanWindow) {
      _pendingWindow = window;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final next = _pendingWindow;
        _pendingWindow = null;
        if (mounted && next != null) _scanner.scanWindow = next;
      });
    }
  }

  bool get _canDeliver => mounted && _foreground && _shown;

  void _onLifecycleChange(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _galleryResume?.complete();
      _galleryResume = null;
    } else {
      _cancelAcquisition();
    }
  }

  void _cancelAcquisition() {
    _acceptGalleryCapture = false;
    _deliveryTimer?.cancel();
    _deliveryTimer = null;
    if (_acquiring) {
      _acquiring = false;
      _viewfinder.reset();
    }
  }

  Future<void> _pickImage() async {
    if (!_canDeliver || _pickingImage || _acquiring) return;
    setState(() => _pickingImage = true);
    try {
      final photo = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (!mounted || !_shown || photo == null) return;
      // The native picker can reply before Flutter receives its resume event.
      if (!_foreground) {
        final resumed = _galleryResume = Completer<void>();
        await resumed.future;
      }
      if (!_canDeliver) return;
      _acceptGalleryCapture = true;
      final bytes = await photo.readAsBytes();
      if (!_canDeliver || !_acceptGalleryCapture) return;
      // readImage itself emits to onDetect, including in continuous mode.
      await _scanner.readImage(bytes);
    } on Exception catch (error) {
      log.warning('Gallery barcode scan failed', error: error.runtimeType);
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (!_canDeliver || _acquiring) return;
    final barcode = capture.barcode;
    if (!barcode.isValid || barcode.text.isEmpty) return;

    if (capture.source == CaptureSource.image) {
      if (!_acceptGalleryCapture) return;
      _acceptGalleryCapture = false;
    } else {
      if (_pickingImage || _pendingWindow != null) return;
      final now = _clock.elapsed;
      final last = _lastCameraCapture;
      if (last != null && now - last < widget.scanDelay) return;
      _lastCameraCapture = now;
    }
    _processQrData(barcode.text);
  }

  void _processQrData(String data) {
    if (_acquiring) return;
    if (data.toLowerCase().startsWith('ur:')) {
      _processUrData(data);
    } else {
      _acquire(data);
    }
  }

  void _haptic() {
    unawaited(HapticFeedback.lightImpact().catchError((_) {}));
  }

  /// Plays the acquisition, then hands [data] over once. With reduced motion
  /// the hand-over is immediate.
  void _acquire(String data) {
    if (_acquiring) return;
    _acquiring = true;
    _viewfinder.lock();
    if (MediaQuery.disableAnimationsOf(context)) {
      _deliver(data);
      return;
    }
    _deliveryTimer = Timer(kQrAcquireDuration, () => _deliver(data));
  }

  void _deliver(String data) {
    _deliveryTimer = null;
    if (!_canDeliver) return;
    widget.onScanned(data);
    if (!mounted) return;
    _acquiring = false;
    _viewfinder.reset();
  }

  void _processUrData(String data) {
    final labels = ScanningLocalizations.of(context);
    try {
      _urReader.receive(data);

      setState(() {
        if (_urReader.expectedParts != null) {
          final percent = (_urReader.progress * 100).toInt();
          _progressText = labels.scanningProgressLabel('$percent');
        } else {
          _progressText = labels.urProgressLabel('${_urReader.processedParts}');
        }
      });

      if (!_urReader.isComplete) _viewfinder.flash();

      if (_urReader.isComplete) {
        if (_urReader.decoded case final result?) {
          setState(() => _progressText = labels.scanningCompletedMessage);
          final decoded = result.toString();
          _urReader.reset();
          _acquire(decoded);
        } else {
          setState(() => _progressText = labels.urDecodingFailedMessage);
        }
      }
    } catch (e) {
      log.severe(
        message: 'UR processing failed',
        error: e.runtimeType,
        trace: StackTrace.current,
      );
      _urReader.reset();
      setState(() => _progressText = labels.urProcessingFailedMessage);
    }
  }
}
