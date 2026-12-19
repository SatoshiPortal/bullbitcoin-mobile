import 'package:signers/signers.dart';
import 'package:bull_ui/pages.dart' show ScanWatchOnlyPage;
import 'package:wallet_import/src/presentation/import_l10n.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:scanning/scanning.dart';
import 'package:wallet_import/src/import_navigation.dart';
import 'package:wallet_import/src/watch_only_qr.dart';
import 'package:primitives/primitives.dart' show Ok;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:go_router/go_router.dart';
import 'package:bull_ui/bull_ui.dart' show BullInstructionsSheet, BullSnackBar;
import 'package:wallet_import/src/device_config.dart';

class ScanWatchOnlyView extends StatefulWidget {
  final SignerDevice? signerDevice;

  const ScanWatchOnlyView({super.key, this.signerDevice});

  @override
  State<ScanWatchOnlyView> createState() => _ScanWatchOnlyViewState();
}

class _ScanWatchOnlyViewState extends State<ScanWatchOnlyView> {
  String _scanned = '';
  bool _handled = false;

  /// The step-by-step sheet of the device being scanned, when it has one.
  VoidCallback? _instructions(BuildContext context) {
    final device = widget.signerDevice;
    if (device == null) return null;
    if (device == SignerDevice.coldcardQ ||
        device == SignerDevice.coldcardMk4) {
      return () => ImportNavigation.showColdcardInstructions(context, device);
    }
    final config = DeviceConfig.configs[device];
    if (config == null) return null;
    return () => BullInstructionsSheet.show(
      context,
      title: config.getInstructionsTitle(context),
      instructions: config.getInstructions(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.signerDevice;
    final deviceName = device == null
        ? null
        : DeviceConfig.configs[device]?.getName(context) ?? device.displayName;
    final instructions = _instructions(context);
    return ScanWatchOnlyPage(
      title: deviceName ?? context.loc.importWatchOnlyScanQR,
      prompt: deviceName == null
          ? null
          : context.loc.importQrDeviceScanPrompt(deviceName),
      instructionsLabel: instructions == null
          ? null
          : context.loc.importQrDeviceButtonInstructions,
      onInstructions: instructions,
      scanner: QrScannerWidget(
        scanDelay: widget.signerDevice?.supportedQrType == QrType.urqr
            ? const Duration(milliseconds: 10)
            : const Duration(milliseconds: 50),
        resolution: ResolutionPreset.high,
        onScanned: (data) async {
          if (_handled) return;
          _handled = true;
          setState(() => _scanned = data);
          try {
            final watchOnly = await readWatchOnlyQr(
              context,
              data,
              device: widget.signerDevice,
            );

            if (!context.mounted) return;
            if (watchOnly case Ok(value: final value?)) {
              ImportNavigation.replaceWithWatchOnly(context, value);
            } else {
              _handled = false;
            }
          } catch (error) {
            if (error is Error) rethrow;
            log.warning('Failed to parse scanned watch-only');
            _handled = false;
          }
        },
      ),
      scannedLabel: _scanned.isEmpty
          ? null
          : _scanned.length > 30
          ? '${_scanned.substring(0, 10)}…${_scanned.substring(_scanned.length - 10)}'
          : _scanned,
      onCopy: () {
        Clipboard.setData(ClipboardData(text: _scanned));
        showCopiedSnackBar(context);
      },
      onBack: context.pop,
    );
  }
}

void showCopiedSnackBar(BuildContext context) {
  BullSnackBar.show(
    context,
    message: context.loc.importWatchOnlyCopiedToClipboard,
  );
}
