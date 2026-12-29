import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart' show BullIcons;
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAutoBuyPage,
        ExchangeAutoBuyReviewPage,
        ExchangeAutoBuyWalletsPage,
        ExchangeDefaultWalletsContinueButton,
        ExchangeDefaultWalletsEditor,
        ExchangeLocalizations;
import 'package:material_ui/material_ui.dart';

const _address = 'tb1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p';

final class ExchangeAutoBuyFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAutoBuyFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final loc = ExchangeLocalizations.of(context);
      final variant = AtlasFixtureVariants.of(context, entry.id);
      void select(String state) =>
          AtlasFixtureVariants.select(context, entry.id, state);
      void exit() =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard');
      return switch (variant) {
        'wallets' => ExchangeAutoBuyWalletsPage(
          onBack: () => select('intro'),
          editor: ExchangeDefaultWalletsEditor(
            showDescription: true,
            rows: [
              (
                icon: BullIcons.currencyBitcoin,
                iconColor: null,
                title: loc.exchangeBitcoinWalletsBitcoinAddressLabel,
                address: _address,
                onTap: () =>
                    AtlasLink.open(context, 'exchange-default-wallets'),
              ),
              (
                icon: BullIcons.waterDrop,
                iconColor: null,
                title: loc.exchangeBitcoinWalletsLightningAddressLabel,
                address: null,
                onTap: () =>
                    AtlasLink.open(context, 'exchange-default-wallets'),
              ),
              (
                icon: BullIcons.waterDrop,
                iconColor: null,
                title: loc.exchangeBitcoinWalletsLiquidAddressLabel,
                address: null,
                onTap: () =>
                    AtlasLink.open(context, 'exchange-default-wallets'),
              ),
            ],
            footer: ExchangeDefaultWalletsContinueButton(
              onPressed: () => select('review'),
            ),
          ),
        ),
        'review' => ExchangeAutoBuyReviewPage(
          bitcoinAddress: _address,
          onBack: () => select('wallets'),
          onConfirm: exit,
        ),
        _ => ExchangeAutoBuyPage(
          restricted: variant == 'restricted',
          onBack: exit,
          onTerms: () {},
          onGetStarted: () => select('wallets'),
        ),
      };
    },
  );
}
