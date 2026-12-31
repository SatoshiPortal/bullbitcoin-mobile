import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:silent_pages/silent_pages.dart'
    show SpScanStartDisplay, SpSetupPage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class SpSetupFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpSetupFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final isImport =
          AtlasFixtureVariants.of(context, entry.id) == 'import-existing';
      return SpSetupPage(
        isBusy: false,
        isCreating: false,
        scanStart: isImport
            ? SpScanStartDisplay.earlierBlock
            : SpScanStartDisplay.fromNow,
        onScanStartChanged: (choice) => AtlasFixtureVariants.select(
          context,
          entry.id,
          choice == SpScanStartDisplay.earlierBlock
              ? 'import-existing'
              : 'new-wallet',
        ),
        servers: spDemoServers,
        // The app's view opens the server sheet; a frame only mounts the page.
        onEditServers: () {},
        // Demonstrate the successful destination without creating a wallet.
        // SpSetupView's `fromNow` branch calls `context.go(successRedirectPath)`
        // (dynamic runtime argument, not statically resolvable by
        // generate_navigation.dart); `earlierBlock` goes to Scan, a child
        // route of the wallet; the atlas routes are flat, so stack both.
        onCreate: () {
          final router = GoRouter.of(context);
          AtlasWalletScope.of(context).silentHasScanned = !isImport;
          if (!isImport) {
            router.go(AtlasLink.locationOf('home-wallet'));
          } else {
            router.go(AtlasLink.locationOf('tools-sp-wallet-detail'));
            AtlasLink.follow(context, AtlasNavigationAction.openSpScan);
          }
        },
      );
    },
  );
}
