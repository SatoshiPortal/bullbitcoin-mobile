import 'package:signers/signers.dart';
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show
        ImportHardwareDevice,
        ImportHardwareInstructionsSheet,
        ScanWatchOnlyPage;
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
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;

class ScanWatchOnlyView extends StatefulWidget {
  final SignerDevice? signerDevice;

  const ScanWatchOnlyView({super.key, this.signerDevice});

  @override
  State<ScanWatchOnlyView> createState() => _ScanWatchOnlyViewState();
}

class _ScanWatchOnlyViewState extends State<ScanWatchOnlyView> {
  String _scanned = '';
  bool _handled = false;

  ImportHardwareDevice? _hardwareDevice(SignerDevice? device) =>
      switch (device) {
        SignerDevice.coldcardQ => ImportHardwareDevice.coldcardQ,
        SignerDevice.coldcardMk4 => ImportHardwareDevice.coldcardMk4,
        SignerDevice.jade => ImportHardwareDevice.jade,
        SignerDevice.keystone => ImportHardwareDevice.keystone,
        SignerDevice.krux => ImportHardwareDevice.krux,
        SignerDevice.passport => ImportHardwareDevice.passport,
        SignerDevice.seedsigner => ImportHardwareDevice.seedSigner,
        SignerDevice.specter => ImportHardwareDevice.specter,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final hardwareDevice = _hardwareDevice(widget.signerDevice);
    return ScanWatchOnlyPage(
      device: hardwareDevice,
      onInstructions: hardwareDevice == null
          ? null
          : () => ImportHardwareInstructionsSheet.show(context, hardwareDevice),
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
