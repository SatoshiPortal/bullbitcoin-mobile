import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ImportHardwareFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportHardwareFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => _page(context, entry.id),
  );
}

ImportHardwarePage _page(BuildContext context, String id) {
  final device = _devices[id];
  if (device == null) {
    throw ArgumentError.value(id, 'id', 'Unknown import device');
  }
  final coldcard = device.coldcard;
  return ImportHardwarePage(
    device: device,
    illustration: const AssetImage('assets/import/QR-Placeholder.png'),
    layoutSize: MediaQuery.sizeOf(context),
    actions: [
      if (device != ImportHardwareDevice.coldcardMk4)
        (
          action: ImportHardwareAction.camera,
          onPressed: () => AtlasLink.open(context, 'import-watch-only-scan'),
        ),
      if (coldcard != null)
        (
          action: ImportHardwareAction.nfc,
          onPressed: () => AtlasLink.follow(
            context,
            AtlasNavigationAction.readImportColdcardNfc,
            onOverlay: () => NfcSessionSheet.show(
              context,
              prompt: NfcSessionPrompt.importColdcard(coldcard),
              scanner: const NfcSessionPolling(),
            ),
          ),
        ),
      (
        action: ImportHardwareAction.instructions,
        onPressed: () => ImportHardwareInstructionsSheet.show(context, device),
      ),
    ],
  );
}

const _devices = {
  'import-coldcard-mk4': ImportHardwareDevice.coldcardMk4,
  'import-coldcard-q': ImportHardwareDevice.coldcardQ,
  'import-jade': ImportHardwareDevice.jade,
  'import-keystone': ImportHardwareDevice.keystone,
  'import-krux': ImportHardwareDevice.krux,
  'import-passport': ImportHardwareDevice.passport,
  'import-seedsigner': ImportHardwareDevice.seedSigner,
  'import-specter': ImportHardwareDevice.specter,
};
