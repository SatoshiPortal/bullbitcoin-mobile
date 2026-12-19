import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ImportHardwareListFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportHardwareListFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _page);

  Widget _page(BuildContext context) {
    ImportHardwareDeviceData link(String title, String id) =>
        (title: title, onTap: () => AtlasLink.open(context, id));

    return ImportHardwareListPage(
      title: 'Hardware wallet',
      description:
          'Your keys stay on the device. Bull watches the balance and '
          'prepares transactions for it to sign.',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'import-home'),
      devices: [
        link('Coldcard Q', 'import-coldcard-q'),
        link('Coldcard Mk4', 'import-coldcard-mk4'),
        link('SeedSigner', 'import-seedsigner'),
        link('Specter', 'import-specter'),
        link('Krux', 'import-krux'),
        link('Blockstream Jade', 'import-jade'),
        link('Foundation Passport', 'import-passport'),
        link('Keystone', 'import-keystone'),
        link('Ledger', 'signers-ledger-import'),
        link('BitBox Nova', 'signers-bitbox-import'),
      ],
    );
  }
}
