import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/funding/presentation/fund_flow.dart';
import 'package:bull_exchange/src/funding/presentation/fund_flow_l10n.dart';
import 'package:bull_exchange/src/funding/presentation/funding_rail_copy.dart';
import 'package:bull_exchange/src/funding/widgets/fund_exchange_jurisdiction_dropdown.dart';
import 'package:bull_exchange/src/funding/widgets/fund_exchange_restricted_card.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart'
    show ExchangeAmountProblem;
import 'package:bull_exchange/src/widgets/flow_option.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullFadingLinearProgress,
        BullListGroup,
        BullPageShell,
        BullSectionHeader,
        BullSpacing,
        BullThemeX,
        Gap;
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
    final busy = switch (view) {
      FundMethodsLoading(problem: null) => true,
      FundMethodsPicking(:final busy) => busy,
      FundMethodsLoading() || FundMethodsRestricted() => false,
    };
    return BullPageShell(
      title: context.loc.exchangeDepositTitle,
      onBack: () => onEvent(const FundBackPressed()),
      progress: BullFadingLinearProgress(
        height: 3,
        trigger: busy,
        backgroundColor: context.bull.background,
        foregroundColor: context.bull.primary,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: switch (view) {
          FundMethodsLoading(problem: null) => const <Widget>[],
          FundMethodsLoading(:final problem?) => [
            ExchangeAmountProblem(
              fundReadProblemMessage(
                context,
                problem,
                otherwise: context.loc.oopsSomethingWentWrong,
              ),
            ),
            const Gap(BullSpacing.md),
            BullButton.primary(
              label: context.loc.retry,
              uppercase: true,
              onPressed: () => onEvent(const FundRetryPressed()),
            ),
          ],
          FundMethodsRestricted() => const [FundExchangeRestrictedCard()],
          FundMethodsPicking() => _picking(context, view),
        },
      ),
    );
  }

  /// Prototype `ex-deposit`: where the bank is, then how to pay.
  List<Widget> _picking(BuildContext context, FundMethodsPicking view) => [
    FundExchangeJurisdictionDropdown(
      value: view.jurisdiction,
      onChanged: (jurisdiction) =>
          onEvent(FundJurisdictionPicked(jurisdiction)),
    ),
    const Gap(BullSpacing.md),
    if (view.rails.isNotEmpty) ...[
      BullSectionHeader(title: context.loc.exchangeDepositHow),
      BullListGroup(
        children: [
          for (final rail in view.rails)
            Builder(
              builder: (context) {
                final tile = rail.tile(context);
                return flowOption(
                  context,
                  title: tile.title,
                  description: tile.subtitle,
                  enabled: !view.busy,
                  onTap: () => onEvent(FundRailPicked(rail)),
                );
              },
            ),
        ],
      ),
    ],
    if (view.problem case final problem?) ...[
      const Gap(BullSpacing.md),
      ExchangeAmountProblem(
        fundReadProblemMessage(
          context,
          problem,
          otherwise: context.loc.fundExchangeErrorFetchingBankCodes,
        ),
      ),
      const Gap(BullSpacing.xs),
      BullButton.secondary(
        label: context.loc.retry,
        onPressed: () => onEvent(const FundRetryPressed()),
      ),
    ],
  ];
}
