import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeLimitIntroPage, ExchangeLimitTargetPage, ExchangeLocalizations;
import 'package:material_ui/material_ui.dart';

final class ExchangeLimitCreateFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeLimitCreateFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      void select(String state) =>
          AtlasFixtureVariants.select(context, entry.id, state);
      if (variant == 'target') {
        final loc = ExchangeLocalizations.of(context);
        return ExchangeLimitTargetPage<String>(
          currencyCode: 'CAD',
          currency: 'CAD',
          price: 90_000,
          indexPrice: 100_000,
          discount: 10,
          choices: [
            (value: 'CAD', label: loc.exchangeBalanceOf('CAD')),
            (value: 'USD', label: loc.exchangeBalanceOf('USD')),
          ],
          onCurrencyChanged: (_) {},
          onBack: () => select('intro'),
        );
      }
      final hasBalance = variant != 'no-balance';
      return ExchangeLimitIntroPage(
        hasBalance: hasBalance,
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard'),
        onAction: hasBalance
            ? () => select('target')
            : () => AtlasLink.open(context, 'exchange-fund'),
      );
    },
  );
}
