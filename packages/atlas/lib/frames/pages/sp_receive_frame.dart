import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:silent_pages/silent_pages.dart' show SpReceivePage;
import 'package:material_ui/material_ui.dart';

class SpReceiveFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpReceiveFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final taprootAddress = switch (variant) {
        'first' => spDemoTaprootAddresses[0],
        'second' => spDemoTaprootAddresses[1],
        _ => '',
      };
      final nextVariant = switch (variant) {
        'empty' => 'first',
        'first' => 'second',
        _ => 'first',
      };
      return SpReceivePage(
        reusableAddress: spDemoReusableAddress,
        taprootAddress: taprootAddress,
        isAutoScanEnabled: AtlasWalletScope.of(context).silentAutoScan,
        isLoading: false,
        onGenerate: () =>
            AtlasFixtureVariants.select(context, entry.id, nextVariant),
        onClose: () =>
            AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
      );
    },
  );
}
