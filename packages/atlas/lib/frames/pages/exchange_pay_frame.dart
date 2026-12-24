import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/exchange_order_frame.dart';
import 'package:exchange_pages/exchange_pages.dart';
import 'package:material_ui/material_ui.dart';

final class ExchangePayFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangePayFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      if (variant == 'entry' || variant == 'review') {
        return exchangeOrderFixture(context, entry, AtlasExchangeOrder.pay);
      }
      final loc = ExchangeLocalizations.of(context);
      void toAmount() =>
          AtlasFixtureVariants.select(context, entry.id, 'entry');
      return ExchangePayRecipientsPage(
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard'),
        content: ExchangeRecipientsListLayout(
          onNew: null,
          list: ExchangeRecipientResults(
            count: variant == 'empty' || variant == 'loading' ? 0 : 1,
            firstPageLoading: variant == 'loading',
            itemBuilder: (context, _) => ExchangeRecipientTile(
              flag: '🇨🇦',
              name: atlasExchangeRecipient,
              details: loc.fundExchangeMethodEmailETransfer,
              onTap: toAmount,
              onDetails: toAmount,
            ),
          ),
        ),
      );
    },
  );
}
