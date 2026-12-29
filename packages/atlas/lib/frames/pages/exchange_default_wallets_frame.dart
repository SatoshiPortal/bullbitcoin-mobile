import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeDefaultWalletsEditor,
        ExchangeDefaultWalletsPage,
        ExchangeLocalizations;
import 'package:bull_ui/bull_ui.dart';

class ExchangeDefaultWalletsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeDefaultWalletsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final loc = ExchangeLocalizations.of(context);
      return ExchangeDefaultWalletsPage(
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'exchange-access'),

        editor: ExchangeDefaultWalletsEditor(
          showDescription: true,
          rows: [
            (
              icon: BullIcons.currencyBitcoin,
              iconColor: null,
              title: loc.exchangeBitcoinWalletsBitcoinAddressLabel,
              address: 'tb1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p',
              onTap: () {},
            ),
            (
              icon: BullIcons.waterDrop,
              iconColor: null,
              title: loc.exchangeBitcoinWalletsLightningAddressLabel,
              address: 'demo@testnet.example',
              onTap: () {},
            ),
            (
              icon: BullIcons.waterDrop,
              iconColor: null,
              title: loc.exchangeBitcoinWalletsLiquidAddressLabel,
              address: null,
              onTap: () {},
            ),
          ],
        ),
      );
    },
  );
}
