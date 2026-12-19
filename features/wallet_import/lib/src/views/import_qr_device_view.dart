import 'package:bull_ui/bull_ui.dart' show BullInstructionsSheet;
import 'package:bull_ui/pages.dart' show ImportHardwarePage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:signers/signers.dart';
import 'package:wallet_import/src/import_navigation.dart';
import 'package:wallet_import/src/presentation/import_l10n.dart';

class ImportQrDeviceView extends StatelessWidget {
  final SignerDevice device;
  final String deviceName;
  final String instructionsTitle;
  final List<String> instructions;

  const ImportQrDeviceView({
    super.key,
    required this.device,
    required this.deviceName,
    required this.instructionsTitle,
    required this.instructions,
  });

  @override
  Widget build(BuildContext context) {
    return ImportHardwarePage(
      title: deviceName,
      headline: context.loc.importQrDeviceTitle(deviceName),
      description: context.loc.importQrDeviceScanPrompt(deviceName),
      warning: device == SignerDevice.jade
          ? context.loc.importQrDeviceJadeFirmwareWarning
          : null,
      onBack: context.pop,
      instructionsLabel: context.loc.importQrDeviceButtonInstructions,
      onInstructions: () => BullInstructionsSheet.show(
        context,
        title: instructionsTitle,
        instructions: instructions,
      ),
      primary: (
        label: context.loc.importQrDeviceButtonOpenCamera,
        icon: Icons.qr_code_scanner,
        onPressed: () =>
            ImportNavigation.openWatchOnlyScanner(context, device: device),
      ),
    );
  }
}
