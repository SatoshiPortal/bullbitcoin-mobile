import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/funding/presentation/fund_flow.dart';
import 'package:bull_exchange/src/funding/widgets/funding_instructions_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullNotice, BullNoticeTone, BullPageShell;
import 'package:exchange/funding.dart';
import 'package:material_ui/material_ui.dart';

/// A rail's instructions, with Done.
class FundInstructionsView extends StatelessWidget {
  const FundInstructionsView({
    super.key,
    required this.rail,
    required this.instructions,
    required this.onOpenLink,
    required this.onEvent,
  });

  final FundingRail rail;
  final FundingInstructions instructions;
  final void Function(Uri link) onOpenLink;
  final void Function(FundFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) {
    return BullPageShell(
      title: context.loc.exchangeDepositTitle,
      onBack: () => onEvent(const FundBackPressed()),
      body: FundingInstructionsView(
        rail: rail,
        instructions: instructions,
        onOpenLink: onOpenLink,
      ),
      footer: BullButton.primary(
        label: context.loc.fundExchangeDoneButton,
        uppercase: true,
        onPressed: () => onEvent(const FundDonePressed()),
      ),
    );
  }
}

/// Why there are no instructions: a refusal (Back only) or a failed read
/// (Retry). Never a page with placeholder values (FUND-1).
class FundProblemView extends StatelessWidget {
  const FundProblemView({
    super.key,
    required this.title,
    required this.message,
    required this.onEvent,
    this.canRetry = false,
  });

  final String? title;
  final String message;
  final bool canRetry;
  final void Function(FundFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return BullPageShell(
      title: context.loc.exchangeDepositTitle,
      onBack: () => onEvent(const FundBackPressed()),
      body: BullNotice(title: title, body: message, tone: BullNoticeTone.error),
      footer: canRetry
          ? BullButton.primary(
              label: context.loc.retry,
              uppercase: true,
              onPressed: () => onEvent(const FundRetryPressed()),
            )
          : null,
    );
  }
}
