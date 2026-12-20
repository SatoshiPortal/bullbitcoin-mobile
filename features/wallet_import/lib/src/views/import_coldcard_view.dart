import 'package:signers/signers.dart';
import 'package:bull_ui/pages.dart'
    show
        ColdcardImportModel,
        ImportHardwareAction,
        ImportHardwareDevice,
        ImportHardwareInstructionsSheet,
        ImportHardwarePage,
        NfcSessionPrompt;
import 'package:wallet_import/src/presentation/import_l10n.dart';
import 'package:bull_ui/app_theme.dart' show Device;
import 'package:bull_logger/bull_logger.dart';
import 'package:scanning/scanning.dart';
import 'package:wallet_import/src/import_navigation.dart';
import 'package:wallet_import/src/domain/watch_only_input.dart';
import 'package:primitives/primitives.dart' show Ok;
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;

class ImportColdcardView extends StatelessWidget {
  static const _supportedDevices = {
    SignerDevice.coldcardQ,
    SignerDevice.coldcardMk4,
  };

  final SignerDevice signerDevice;
  final ImageProvider<Object> qrIllustration;

  factory ImportColdcardView({
    Key? key,
    required SignerDevice signerDevice,
    required ImageProvider<Object> qrIllustration,
  }) {
    if (!_supportedDevices.contains(signerDevice)) {
      throw ArgumentError.value(
        signerDevice,
        'signerDevice',
        'Only Coldcard Q and Coldcard Mk4 are supported',
      );
    }

    return ImportColdcardView._(
      key: key,
      signerDevice: signerDevice,
      qrIllustration: qrIllustration,
    );
  }

  const ImportColdcardView._({
    super.key,
    required this.signerDevice,
    required this.qrIllustration,
  });

  Future<void> _handleNfcData(BuildContext context, String payload) async {
    final wallet = await WatchOnlyInput.parse(
      payload,
      signerDevice: signerDevice,
    );
    if (!context.mounted) return;
    if (wallet case Ok(:final value)) {
      ImportNavigation.replaceWithWatchOnly(context, value);
    } else {
      log.warning('Failed to parse Coldcard wallet data received via NFC');
      BullSnackBar.show(
        context,
        message: context.loc.importColdcardInvalidWalletData,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isQ = signerDevice == SignerDevice.coldcardQ;
    final device = isQ
        ? ImportHardwareDevice.coldcardQ
        : ImportHardwareDevice.coldcardMk4;

    return ImportHardwarePage(
      device: device,
      layoutSize: Device.screen,
      illustration: qrIllustration,
      actions: [
        if (isQ)
          (
            action: ImportHardwareAction.camera,
            onPressed: () => ImportNavigation.openWatchOnlyScanner(
              context,
              device: signerDevice,
            ),
          ),
        (
          action: ImportHardwareAction.nfc,
          onPressed: () => NfcBottomSheet.showReadNfc(
            context: context,
            prompt: NfcSessionPrompt.importColdcard(
              isQ ? ColdcardImportModel.q : ColdcardImportModel.mk4,
            ),
            onDataReceived: (payload) => _handleNfcData(context, payload),
          ),
        ),
        (
          action: ImportHardwareAction.instructions,
          onPressed: () =>
              ImportHardwareInstructionsSheet.show(context, device),
        ),
      ],
    );
  }
}
