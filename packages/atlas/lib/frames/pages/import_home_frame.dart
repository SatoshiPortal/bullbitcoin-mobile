import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ImportHomeFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportHomeFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _ImportHomeFixture(),
  );
}

class _ImportHomeFixture extends StatelessWidget {
  const _ImportHomeFixture();

  @override
  Widget build(BuildContext context) {
    ImportHomeActionData link(String title, String id) =>
        (title: title, onTap: () => AtlasLink.open(context, id));

    return ImportHomeView(
      title: 'Add a new wallet',
      genericTitle: 'Generic wallets',
      genericActions: [
        link('Import Mnemonic', 'import-mnemonic'),
        link('Import watch-only', 'import-watch-only'),
      ],
      hardwareTitle: 'Hardware wallets',
      hardwareActions: [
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
