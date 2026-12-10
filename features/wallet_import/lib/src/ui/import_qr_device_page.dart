import 'package:signers/signers.dart';
import 'package:bull_ui/pages.dart' show ImportHardwarePage;
import 'package:wallet_import/src/presentation/import_l10n.dart';
import 'package:wallet_import/src/import_navigation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart' show BullInstructionsSheet;

class ImportQrDevicePage extends StatelessWidget {
  final SignerDevice device;
  final ImageProvider<Object> illustration;
  final String deviceName;
  final String instructionsTitle;
  final List<String> instructions;

  const ImportQrDevicePage({
    super.key,
    required this.device,
    required this.illustration,
    required this.deviceName,
    required this.instructionsTitle,
    required this.instructions,
  });

  @override
  Widget build(BuildContext context) {
    return ImportHardwarePage(
      title: context.loc.importQrDeviceTitle(deviceName),
      description: context.loc.importQrDeviceScanPrompt(deviceName),
      illustration: illustration,
      layoutSize: MediaQuery.sizeOf(context),
      warning: device == SignerDevice.jade
          ? context.loc.importQrDeviceJadeFirmwareWarning
          : null,
      actions: [
        (
          label: context.loc.importQrDeviceButtonOpenCamera,
          onPressed: () =>
              ImportNavigation.openWatchOnlyScanner(context, device: device),
        ),
        (
          label: context.loc.importQrDeviceButtonInstructions,
          onPressed: () => BullInstructionsSheet.show(
            context,
            title: instructionsTitle,
            instructions: instructions,
          ),
        ),
      ],
    );
  }
}
