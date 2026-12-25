import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart' show BullStatusTone;
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeLimitCancelAction,
        ExchangeLimitDetailsActions,
        ExchangeLimitOrderDetailsPage,
        ExchangeLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

final class ExchangeLimitDetailsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeLimitDetailsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'orderId': 'atlas-limit-order'},
    builder: (context) {
      final loc = ExchangeLocalizations.of(context);
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final waiting = variant == 'active' || variant.isEmpty;
      void select(String state) =>
          AtlasFixtureVariants.select(context, entry.id, state);
      void exit() =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard');
      final failure = variant == 'missing';
      final loading = variant == 'loading';
      return ExchangeLimitOrderDetailsPage(
        onBack: exit,
        loading: loading,
        failure: failure ? loc.limitOrderNotFoundError : null,
        onRetry: failure ? () => select('active') : null,
        summary: failure || loading
            ? null
            : (
                status: waiting ? null : loc.limitOrderStatusCancelled,
                statusTone: BullStatusTone.neutral,
                waiting: waiting,
                targetPrice: '90,000.00 CAD',
                amount: FormatAmount.fiat(120, 'CAD'),
                currency: 'CAD',
                address: 'tb1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p',
                created: MaterialLocalizations.of(context)
                    .formatMediumDate(DateTime(2026, 12, 1)),
                problem: null,
              ),
        footer: failure || loading
            ? null
            : ExchangeLimitDetailsActions(
                cancelAction: waiting
                    ? ExchangeLimitCancelAction.cancel
                    : ExchangeLimitCancelAction.unavailable,
                onCancel: () async {
                  final confirmed =
                      await ExchangeLimitDetailsActions.confirmCancellation(
                        context,
                      );
                  if (context.mounted && confirmed) select('cancelled');
                },
                onRetry: () => select('active'),
                onSupport: () =>
                    AtlasLink.open(context, 'exchange-support-chat'),
                onDone: exit,
              ),
      );
    },
  );
}
