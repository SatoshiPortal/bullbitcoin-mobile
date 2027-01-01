import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';

import '../ark_lightning_wallet_sheet.dart';
import '../domain/ark_lightning_wallet.dart';
import 'ark_transfer_facade.dart';

export 'ark_transfer_facade.dart'
    show ArkTransferBoardEntry, ArkTransferPaymentEntry;

/// An account selector for a read-only page, never funding authority.
final class ArkAccountEntry {
  final ArkAccountId account;
  const ArkAccountEntry(this.account);
}

/// Opens the emergency exits of [account], read-only like [ArkAccountEntry].
final class ArkExitsEntry {
  final ArkAccountId account;

  /// The exit to open on; null opens the list.
  final String? exit;
  const ArkExitsEntry(this.account, {this.exit});
}

/// Explicit Ark entry. General Receive and payment-route preferences are not
/// part of this surface. The captured account survives subsequent UI changes.
final class ArkPaymentEntry {
  final ArkAccountId account;
  final String destination;
  const ArkPaymentEntry(this.account, {this.destination = ''});
}

/// Opens Receive of [account] on its Lightning side.
final class ArkLightningReceiveEntry {
  final ArkAccountId account;
  const ArkLightningReceiveEntry(this.account);
}

/// A route selector, not recovery authority. The page reads its own journal.
final class ArkClaimRecoveryEntry {
  final ArkAccountId account;
  final String operationId;
  const ArkClaimRecoveryEntry(this.account, this.operationId);
}

abstract final class ArkNavigation {
  static void open(BuildContext context) => context.push('/ark');

  /// The page that sets up the wallet's Lightning address, then shows it.
  static Future<void> lightningAddress(BuildContext context) =>
      context.push<void>('/ark/lightning-address');

  /// Receives Lightning in Ark if that is the user's pick, asking the first time. False when the payment belongs in Liquid; a null [choice] means Ark is off.
  static Future<bool> receiveLightning(
    BuildContext context,
    ArkLightningChoice? choice,
  ) async {
    if (choice == null) return false;
    if (!context.mounted) return true;
    final wallet =
        choice.wallet ?? await ArkLightningWalletSheet.show(context, choice);
    if (wallet == ArkLightningWallet.liquid) return false;
    if (wallet == ArkLightningWallet.ark && context.mounted) {
      unawaited(
        context.push(
          '/ark/receive',
          extra: ArkLightningReceiveEntry(choice.account),
        ),
      );
    }
    return true;
  }

  /// Opens on the review of [invoice], and comes back saying why when it cannot be paid.
  static void payInvoice(
    BuildContext context,
    ArkAccountId account, {
    required String invoice,
    required Sats amount,
  }) => context.push(
    '/ark/pay',
    extra: ArkTransferPaymentEntry(
      account: account,
      destination: invoice,
      amount: amount,
    ),
  );

  static void account(BuildContext context, ArkAccountId account) =>
      context.push('/ark/account', extra: ArkAccountEntry(account));
  static void exits(
    BuildContext context,
    ArkAccountId account, {
    String? exit,
  }) => context.push('/ark/exits', extra: ArkExitsEntry(account, exit: exit));
  static void reviewClaimRecovery(
    BuildContext context,
    ArkAccountId account,
    String operationId,
  ) => context.push(
    '/ark/claim-recovery',
    extra: ArkClaimRecoveryEntry(account, operationId),
  );
  static void send(
    BuildContext context,
    ArkAccountId account, {
    String destination = '',
  }) => context.push(
    '/ark/pay',
    extra: ArkPaymentEntry(account, destination: destination),
  );
}
