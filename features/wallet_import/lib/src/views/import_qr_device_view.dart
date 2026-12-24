import 'package:wallet_import_pages/wallet_import_pages.dart'
    show
        ImportHardwareAction,
        ImportHardwareDevice,
        ImportHardwareInstructionsSheet,
        ImportHardwarePage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:signers/signers.dart';
import 'package:wallet_import/src/import_navigation.dart';

class ImportQrDeviceView extends StatelessWidget {
  final ImportHardwareDevice device;
  final SignerDevice signer;

  const ImportQrDeviceView({
    super.key,
    required this.device,
    required this.signer,
  });

  @override
  Widget build(BuildContext context) => ImportHardwarePage(
    device: device,
    onBack: context.pop,
    onInstructions: () => ImportHardwareInstructionsSheet.show(context, device),
    primary: (
      action: ImportHardwareAction.camera,
      onPressed: () =>
          ImportNavigation.openWatchOnlyScanner(context, device: signer),
    ),
  );
}
