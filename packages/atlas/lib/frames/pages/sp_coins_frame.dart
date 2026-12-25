import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:silent_pages/silent_pages.dart' show SpCoinsPage;
import 'package:material_ui/material_ui.dart';

class SpCoinsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpCoinsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: (context) => SpCoinsPage(
      coins: spDemoCoins(
        hasScanned: AtlasWalletScope.of(context).silentHasScanned,
      ),
      onBack: () => AtlasLink.back(context),
    ),
  );
}
