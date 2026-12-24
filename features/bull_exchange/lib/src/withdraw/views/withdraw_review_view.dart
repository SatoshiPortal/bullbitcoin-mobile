import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/payout_rail_l10n.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/withdraw/presentation/withdraw_flow.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountHero, BullDetailsTableItem, BullStackAction;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeReviewPage;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

/// The created withdrawal and its Confirm. [confirm] is null before the
/// first Confirm; afterwards the page shows the confirm step's state: busy
/// while confirming or re-reading, the problem and the exit it allows
/// otherwise. Confirm is never offered while the outcome may be unknown.
class WithdrawReviewView extends StatelessWidget {
  const WithdrawReviewView({
    super.key,
    required this.recipient,
    required this.order,
    required this.confirm,
    required this.onEvent,
  });

  final ReadyRecipient recipient;
  final WithdrawOrder order;
  final WithdrawConfirmState? confirm;
  final void Function(WithdrawFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) {
    final onRail = recipient.chosen.recipient.onRail;
    final account = switch (onRail.accountRows) {
      [final row, ...] => (label: row.field.label(context), value: row.value),
      [] => (label: context.loc.withdrawConfirmBankAccount, value: '-'),
    };
    final confirm = this.confirm;
    final busy = switch (confirm) {
      ConfirmConfirming() || ConfirmVerifying() => true,
      null ||
      ConfirmWriteRefused() ||
      ConfirmFailed() ||
      ConfirmUnverified() ||
      ConfirmConfirmed() ||
      ConfirmSessionEnded() ||
      ConfirmLeft() => false,
    };
    final notice = switch (confirm) {
      ConfirmVerifying() => context.loc.exchangeStepVerifying,
      _ => null,
    };
    final problem = switch (confirm) {
      ConfirmWriteRefused(:final refusal) => refusal.toTranslated(context),
      ConfirmFailed(:final problem) => problem.toTranslated(context),
      ConfirmUnverified(:final problem) =>
        '${context.loc.withdrawConfirmOutcomeUnknownError}\n'
            '${problem.toTranslated(context)}',
      null ||
      ConfirmConfirming() ||
      ConfirmVerifying() ||
      ConfirmConfirmed() ||
      ConfirmSessionEnded() ||
      ConfirmLeft() => null,
    };
    final label = switch (confirm) {
      ConfirmUnverified() ||
      ConfirmVerifying() => context.loc.withdrawConfirmCheckAgainButton,
      null ||
      ConfirmConfirming() ||
      ConfirmWriteRefused() ||
      ConfirmFailed() ||
      ConfirmConfirmed() ||
      ConfirmSessionEnded() ||
      ConfirmLeft() => context.loc.withdrawConfirmButton,
    };
    final amount = FormatAmount.fiat(order.payoutAmount, order.payoutCurrency);
    // Prototype `ex-withdraw-review`: the amount to the bank, the account
    // and the action naming the amount.
    return ExchangeReviewPage(
      title: context.loc.exchangeWithdrawTitle,
      // The review is the only page of its state: Back is the flow's.
      onBack: () => onEvent(const WithdrawBackPressed()),
      busy: busy,
      hero: BullAmountHero(
        amount: amount,
        unit: null,
        fiat: context.loc.exchangeWithdrawToBank,
      ),
      rows: [
        BullDetailsTableItem(
          label: account.label,
          displayValue: account.value,
          mutedLabel: true,
        ),
        BullDetailsTableItem(
          label: context.loc.withdrawConfirmRecipientName,
          displayValue: onRail.displayName ?? '-',
          mutedLabel: true,
        ),
        BullDetailsTableItem(
          label: context.loc.exchangeSellFrom,
          displayValue: context.loc.exchangeBalanceOf(order.payoutCurrency),
          mutedLabel: true,
        ),
      ],
      below: [
        if (notice != null) ExchangeProgressNotice(notice),
        if (problem != null) ExchangeAmountProblem(problem),
      ],
      action: BullStackAction(
        label: switch (confirm) {
          ConfirmUnverified() || ConfirmVerifying() => label,
          _ => context.loc.exchangeWithdrawAmount(amount),
        },
        onPressed: busy ? null : () => onEvent(const WithdrawConfirmPressed()),
      ),
    );
  }
}
