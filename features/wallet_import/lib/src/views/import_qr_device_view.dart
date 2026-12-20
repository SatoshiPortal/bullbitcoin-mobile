import 'package:bull_ui/pages.dart'
    show
        ImportHardwareAction,
        ImportHardwareDevice,
        ImportHardwareInstructionsSheet,
        ImportHardwarePage;
import 'package:material_ui/material_ui.dart';
import 'package:signers/signers.dart';
import 'package:wallet_import/src/import_navigation.dart';

class ImportQrDeviceView extends StatelessWidget {
  final ImportHardwareDevice device;
  final SignerDevice signer;
  final ImageProvider<Object> illustration;

  const ImportQrDeviceView({
    super.key,
    required this.device,
    required this.signer,
    required this.illustration,
  });

  @override
  Widget build(BuildContext context) => ImportHardwarePage(
    device: device,
    illustration: illustration,
    layoutSize: MediaQuery.sizeOf(context),
    actions: [
      (
        action: ImportHardwareAction.camera,
        onPressed: () =>
            ImportNavigation.openWatchOnlyScanner(context, device: signer),
      ),
      (
        action: ImportHardwareAction.instructions,
        onPressed: () => ImportHardwareInstructionsSheet.show(context, device),
      ),
    ],
  );
}
