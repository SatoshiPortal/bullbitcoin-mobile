import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/funding/presentation/fund_flow.dart';
import 'package:bull_exchange/src/funding/presentation/fund_flow_l10n.dart';
import 'package:bull_exchange/src/funding/presentation/funding_rail_copy.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart'
    show ExchangeAmountProblem;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeFundMethodsPage;
import 'package:exchange/exchange.dart';
import 'package:exchange/funding.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';

/// What the bottom page of the fund flow shows.
sealed class FundMethodsState {
  const FundMethodsState();
}

/// The account is being read, or its read failed ([problem]).
final class FundMethodsLoading extends FundMethodsState {
  final ReadProblem? problem;

  const FundMethodsLoading(this.problem);
}

final class FundMethodsRestricted extends FundMethodsState {
  const FundMethodsRestricted();
}

/// The tiles of [jurisdiction]. [busy] while a tap is being answered;
/// [problem] when the COP bank list could not be read.
final class FundMethodsPicking extends FundMethodsState {
  final Jurisdiction? jurisdiction;
  final List<FundingRail> rails;
  final bool busy;
  final ReadProblem? problem;

  const FundMethodsPicking(
    this.jurisdiction,
    this.rails, {
    this.busy = false,
    this.problem,
  });
}

/// The fund flow's first page: the account load, the restricted card, or
/// the jurisdiction and its rail tiles.
class FundMethodsView extends StatelessWidget {
  const FundMethodsView({super.key, required this.view, required this.onEvent});

  final FundMethodsState view;
  final void Function(FundFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) {
    final view = this.view;
    final loc = context.loc;
    final problem = switch (view) {
      FundMethodsLoading(:final problem) ||
      FundMethodsPicking(:final problem) => problem,
      FundMethodsRestricted() => null,
    };
    final picking = view is FundMethodsPicking ? view : null;
    return ExchangeFundMethodsPage<Jurisdiction>(
      onBack: () => onEvent(const FundBackPressed()),
      busy:
          view is FundMethodsLoading && problem == null ||
          (picking?.busy ?? false),
      restricted: view is FundMethodsRestricted,
      picking: picking != null,
      jurisdiction: picking?.jurisdiction,
      jurisdictions: [
        for (final country in Jurisdiction.values)
          (
            value: country,
            label: switch (country) {
              Jurisdiction.canada => loc.fundExchangeJurisdictionCanada,
              Jurisdiction.europe => loc.fundExchangeJurisdictionEurope,
              Jurisdiction.mexico => loc.fundExchangeJurisdictionMexico,
              Jurisdiction.costaRica => loc.fundExchangeJurisdictionCostaRica,
              Jurisdiction.argentina => loc.fundExchangeJurisdictionArgentina,
              Jurisdiction.colombia => loc.fundExchangeJurisdictionColombia,
            },
          ),
      ],
      onJurisdiction: (jurisdiction) =>
          onEvent(FundJurisdictionPicked(jurisdiction)),
      methods: [
        for (final rail in picking?.rails ?? const <FundingRail>[])
          _choice(context, rail),
      ],
      problem: problem == null
          ? null
          : ExchangeAmountProblem(
              fundReadProblemMessage(
                context,
                problem,
                otherwise: picking == null
                    ? loc.oopsSomethingWentWrong
                    : loc.fundExchangeErrorFetchingBankCodes,
              ),
            ),
      onRetry: () => onEvent(const FundRetryPressed()),
    );
  }

  ({String title, String subtitle, VoidCallback onTap}) _choice(
    BuildContext context,
    FundingRail rail,
  ) {
    final tile = rail.tile(context);
    return (
      title: tile.title,
      subtitle: tile.subtitle,
      onTap: () => onEvent(FundRailPicked(rail)),
    );
  }
}
