import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:primitives/primitives.dart';

import '../ark_exit_animation_policy.dart';

/// What holds a started exit until the user does something.
enum ArkExitHold { funds, fees, stuck }

/// What an exit is doing now: a title, where it stands, and what happens next.
typedef ArkExitNow = ({String title, String? line, String text});

ArkExitNow? arkExitNow(
  ArkLocalizations l10n,
  ArkExit exit, {
  int? delayBlocksLeft,
  ArkExitHold? hold,
  String Function(Sats sats)? formatSats,
  Sats? missing,
}) {
  // Once its transactions are confirmed, nothing holds an exit but its delay.
  final pending =
      exit.status == ArkExitStatus.pending && exit.claimableHeight == null;
  return switch (exit.status) {
    ArkExitStatus.unknown ||
    ArkExitStatus.none ||
    ArkExitStatus.canceled => null,
    _ when pending && hold == ArkExitHold.fees => (
      title: l10n.exitNowPaused,
      line: l10n.exitNowFeesWentUp,
      text: l10n.arkExitFeesTooHigh,
    ),
    _ when pending && hold == ArkExitHold.funds && missing != null => (
      title: l10n.exitNowPaused,
      line: l10n.exitNowFeesNeeded,
      text: l10n.exitWaitingForFunds(
        formatSats?.call(missing) ?? '${missing.value} sats',
      ),
    ),
    _ when pending && hold == ArkExitHold.stuck => (
      title: l10n.exitNowPaused,
      line: null,
      text: l10n.arkExitStuck,
    ),
    ArkExitStatus.pending when exit.claimableHeight == null => (
      title: l10n.exitNowConfirming,
      line: exit.transactions.isEmpty
          ? null
          : l10n.exitNowTransactionsConfirmed(
              arkExitConfirmedTransactions(exit),
              exit.transactions.length,
            ),
      text: [
        l10n.exitNowConfirmingText,
        if (exit.delayBlocks case final blocks?)
          l10n.exitNowNextDelay(blocks, _hours(blocks)),
      ].join(' '),
    ),
    ArkExitStatus.pending => (
      title: l10n.exitNowDelay,
      line: delayBlocksLeft == null || delayBlocksLeft <= 0
          ? null
          : l10n.exitNowBlocksLeft(delayBlocksLeft, _hours(delayBlocksLeft)),
      text: l10n.exitNowDelayText,
    ),
    ArkExitStatus.claimable => (
      title: l10n.exitNowClaiming,
      line: l10n.exitStepDelayDone,
      text: l10n.exitNowClaimingText,
    ),
    ArkExitStatus.submitted => (
      title: l10n.exitNowClaimSent,
      line: l10n.exitNowClaimSentLine,
      text: l10n.exitNowClaimSentText,
    ),
    ArkExitStatus.claimed => (
      title: l10n.exitNowDone,
      line: null,
      text: l10n.exitNowDoneText,
    ),
    ArkExitStatus.failed => (
      title: l10n.exitNowFailed,
      line: null,
      text: l10n.exitDetailFailed,
    ),
  };
}

/// Names of the four stages inside the drawing, the current one with its observed progress.
List<String> arkExitSteps(
  ArkLocalizations l10n,
  ArkExit exit, {
  int? delayBlocksLeft,
}) => [
  l10n.exitStepStarted,
  exit.status == ArkExitStatus.pending &&
          exit.claimableHeight == null &&
          exit.transactions.isNotEmpty
      ? l10n.exitNowTransactionsConfirmed(
          arkExitConfirmedTransactions(exit),
          exit.transactions.length,
        )
      : l10n.exitTransactions,
  exit.status == ArkExitStatus.pending &&
          delayBlocksLeft != null &&
          delayBlocksLeft > 0
      ? l10n.exitStepDelayBlocksLeft(delayBlocksLeft)
      : l10n.exitStepDelay,
  switch (exit.status) {
    ArkExitStatus.claimable => l10n.exitStatusClaimable,
    ArkExitStatus.submitted => l10n.exitProgressClaimBroadcast,
    ArkExitStatus.claimed => l10n.exitClaimConfirmed,
    _ => l10n.exitStepClaim,
  },
];

/// At ten minutes a block.
int _hours(int blocks) => (blocks / 6).ceil();
