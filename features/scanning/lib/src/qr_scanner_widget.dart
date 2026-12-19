import 'dart:async';

import 'package:signers/signers.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullShapesX,
        BullThemeX,
        BullTypographyX,
        QrViewfinderController,
        kQrAcquireDuration,
        kQrAssumedPreviewAspectRatio,
        kQrCropPercent,
        qrPreviewAspectRatio;
import 'package:bull_ui/pages.dart' show QrScannerSurface;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_zxing/flutter_zxing.dart';

import '../generated/l10n/scanning_localizations.dart';

class QrScannerWidget extends StatefulWidget {
  final void Function(String data) onScanned;
  final ResolutionPreset resolution;
  final Duration scanDelay;

  const QrScannerWidget({
    super.key,
    required this.onScanned,
    this.resolution = ResolutionPreset.high,
    this.scanDelay = const Duration(milliseconds: 1000),
  });

  @override
  State<QrScannerWidget> createState() => _ScannerState();
}

class _ScannerState extends State<QrScannerWidget> {
  final UrQrReader _urReader = UrQrReader();
  CameraController? _camera;
  double _previewAspectRatio = kQrAssumedPreviewAspectRatio;
  late final QrViewfinderController _viewfinder = QrViewfinderController(
    onGreen: _haptic,
  );
  Timer? _deliveryTimer;

  /// True from the moment a code is accepted until it has been handed over.
  /// Scans that arrive in between are ignored.
  bool _acquiring = false;
  String _progressText = '';

  @override
  void dispose() {
    _deliveryTimer?.cancel();
    _viewfinder.dispose();
    _camera?.removeListener(_syncPreviewAspectRatio);
    super.dispose();
    zx.stopCameraProcessing();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        QrScannerSurface(
          controller: _viewfinder,
          previewAspectRatio: _previewAspectRatio,
          preview: ReaderWidget(
            scanDelay: widget.scanDelay,
            scanDelaySuccess: widget.scanDelay,
            onScan: (result) {
              if (!mounted) return;

              final text = result.text;
              if (result.isValid && text != null && text.isNotEmpty) {
                _processQrData(text);
              }
            },
            resolution: widget.resolution,
            cropPercent: kQrCropPercent,
            onControllerCreated: _onControllerCreated,
            showScannerOverlay: false,
            showGallery: true,
            tryInverted: true,
          ),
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

  void _onControllerCreated(CameraController? controller, Exception? error) {
    if (!mounted) return;
    _camera?.removeListener(_syncPreviewAspectRatio);
    _camera = controller;
    controller?.addListener(_syncPreviewAspectRatio);
    _syncPreviewAspectRatio();
  }

  /// Follows the preview shape `ReaderWidget` lays out, so the viewfinder keeps
  /// marking the square that is decoded after a rotation or a camera switch.
  void _syncPreviewAspectRatio() {
    final value = _camera?.value;
    if (!mounted || value == null || value.previewSize == null) return;
    final ratio = qrPreviewAspectRatio(
      sensorAspectRatio: value.aspectRatio,
      orientation:
          value.previewPauseOrientation ??
          value.lockedCaptureOrientation ??
          value.deviceOrientation,
    );
    if (ratio.isFinite && ratio > 0 && ratio != _previewAspectRatio) {
      setState(() => _previewAspectRatio = ratio);
    }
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
    if (!mounted) return;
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
