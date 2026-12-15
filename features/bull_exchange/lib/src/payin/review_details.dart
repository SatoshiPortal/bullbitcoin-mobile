import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/payout_rail_l10n.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAsyncStatus,
        BullAsyncStatusState,
        BullCopyValue,
        BullDetailsTableItem,
        BullTextLink,
        BullTypographyX,
        bullShortIdentifier;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

/// The deposit a payin from [source] goes to: showing it is the user's way
/// to notice if it ever changed under them.
Widget? payinDepositRow(
  BuildContext context, {
  required String label,
  required Order order,
  required PayinSource source,
}) => switch (source.rail.rail.depositOf(order)) {
  DepositGiven(target: OnchainDeposit(:final address)) => _address(
    context,
    label,
    address,
    order.isTestnet ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet,
  ),
  DepositGiven(target: LiquidDeposit(:final address)) => _address(
    context,
    label,
    address,
    order.isTestnet ? LiquidNetwork.testnet : LiquidNetwork.mainnet,
  ),
  DepositGiven(target: LightningInvoiceDeposit(:final invoice)) => _copyable(
    context,
    label,
    invoice,
  ),
  DepositNotGiven() || DepositOnOtherRail() => null,
};

BullDetailsTableItem _address(
  BuildContext context,
  String label,
  String address,
  Network network,
) {
  final loc = context.loc;
  final shortened = bullShortIdentifier(address);
  return BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    singleLineLabel: true,
    displayWidget: BullTextLink(
      text: shortened,
      semanticsLabel: '$label: $shortened',
      textAlign: TextAlign.end,
      onTap: () => AddressIdentifierSheet.show(
        context,
        title: label,
        address: address,
        network: network,
        copyLabel: loc.copyDialogButton,
        copiedMessage: loc.copiedToClipboard,
        shareLabel: loc.detailsShare,
        explorerLabel: loc.detailsViewInExplorer,
        failureMessage: loc.oopsSomethingWentWrong,
      ),
    ),
  );
}

BullDetailsTableItem _copyable(
  BuildContext context,
  String label,
  String value,
) => BullDetailsTableItem(
  label: label,
  mutedLabel: true,
  singleLineLabel: true,
  displayWidget: BullCopyValue(
    value: value,
    text: bullShortIdentifier(value),
    textAlign: TextAlign.end,
    copiedMessage: context.loc.copiedToClipboard,
  ),
);

/// The payout rows of a recipient: its payout method, name and first
/// account detail (copyable).
List<Widget> recipientReviewRows(
  BuildContext context, {
  required ReadyRecipient recipient,
  required String methodLabel,
  required String nameLabel,
}) {
  final details = recipient.chosen.recipient.onRail;
  final account = details.accountRows.firstOrNull;
  return [
    BullDetailsTableItem(
      label: methodLabel,
      displayValue: recipient.rail.label(context),
      mutedLabel: true,
    ),
    if (details.displayName case final name? when name.trim().isNotEmpty)
      BullDetailsTableItem(
        label: nameLabel,
        displayValue: name,
        mutedLabel: true,
      ),
    if (account != null)
      _copyable(context, account.field.label(context), account.value),
  ];
}

/// The payin amount in sats of [order].
int payinAmountSat(Order order) => (order.payinAmount * 100000000).round();

/// The order's price in its payout currency per BTC, for the fee sheet's
/// fiat values; null when the order has no payin amount.
double? payinExchangeRate(Order order) =>
    order.payinAmount == 0 ? null : order.payoutAmount / order.payinAmount;

/// Whether the review offers the payjoin switch: an on-chain payin from an
/// app wallet to an order that published a payjoin URI.
bool payjoinOffered(Order order, PayinSource source) =>
    order.payjoinBip21 != null &&
    switch (source) {
      PayinFromAppWallet(rail: BtcNetwork.bitcoin) => true,
      PayinFromAppWallet() || PayinFromExternal() => false,
    };

/// Under a sell or pay "payment received" headline: [balanceNote] (what
/// happens to the fiat) and how the payin went out when a payjoin was
/// offered (in progress, via payjoin, via a regular send).
Widget? payinDoneMessage(
  BuildContext context,
  Order order, {
  required String? balanceNote,
}) {
  final payjoin = switch (order.payjoinOutcome) {
    OrderPayjoinOutcome.inProgress => BullAsyncStatusState.inProgress,
    OrderPayjoinOutcome.succeeded => BullAsyncStatusState.succeeded,
    OrderPayjoinOutcome.plainSend => BullAsyncStatusState.fallback,
    OrderPayjoinOutcome.none || OrderPayjoinOutcome.abandoned => null,
  };
  if (balanceNote == null && payjoin == null) return null;
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (balanceNote != null) Text(balanceNote, textAlign: TextAlign.center),
      if (balanceNote != null && payjoin != null) const SizedBox(height: 10),
      if (payjoin != null)
        BullAsyncStatus(
          state: payjoin,
          inProgressLabel: context.loc.payjoinInProgress,
          succeededLabel: context.loc.payjoinViaPayjoin,
          fallbackLabel: context.loc.payjoinViaRegularSend,
          inProgressColor: context.appColors.secondary,
          successColor: context.appColors.success,
          textStyle: context.bullType.body,
        ),
    ],
  );
}

/// "Pay from wallet": the app wallet's label, or the setup wallets' names.
Widget? payinWalletRow(
  BuildContext context, {
  required String label,
  required PayinSource source,
  required String secureBitcoinWallet,
  required String instantPayments,
}) => switch (source) {
  PayinFromAppWallet(label: final name?) => BullDetailsTableItem(
    label: label,
    displayValue: name,
  ),
  PayinFromAppWallet(isDefault: true, :final rail) => BullDetailsTableItem(
    label: label,
    displayValue: rail == BtcNetwork.liquid
        ? instantPayments
        : secureBitcoinWallet,
  ),
  PayinFromAppWallet() || PayinFromExternal() => null,
};
