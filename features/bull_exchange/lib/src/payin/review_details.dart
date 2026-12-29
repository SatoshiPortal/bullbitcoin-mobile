import 'package:address_view/address_view.dart' show AddressIdentifierSheet;
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/payout_rail_l10n.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAsyncStatus,
        BullAsyncStatusState,
        BullCopyValue,
        BullDetailsTableItem,
        BullIdentifierSheet,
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
  DepositGiven(target: OnchainDeposit(:final address)) => reviewAddressRow(
    context,
    label,
    address,
    order.isTestnet ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet,
  ),
  DepositGiven(target: LiquidDeposit(:final address)) => reviewAddressRow(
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

BullDetailsTableItem reviewAddressRow(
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
      copyValue: address,
      copiedMessage: loc.copiedToClipboard,
      onLongPressHint: loc.copyDialogButton,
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
    semanticsLabel: '$label: ${bullShortIdentifier(value)}',
    copiedMessage: context.loc.copiedToClipboard,
  ),
);

/// Where the payout goes, as the user checks it before Confirm. Read as
/// words (email, phone, payee): shown whole, wrapping, a tap copies. Codes
/// (IBAN, account, CLABE, card…): shortened like an address, a tap opens the
/// whole value with Copy, a long press copies.
BullDetailsTableItem _accountRow(BuildContext context, AccountRow account) {
  final label = account.field.label(context);
  final value = account.value;
  final loc = context.loc;
  return switch (account.field) {
    AccountField.email ||
    AccountField.phone ||
    AccountField.payee => BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      singleLineLabel: true,
      displayWidget: BullCopyValue(
        value: value,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $value',
        copiedMessage: loc.copiedToClipboard,
      ),
    ),
    AccountField.accountNumber ||
    AccountField.bankAccount ||
    AccountField.iban ||
    AccountField.clabe ||
    AccountField.card ||
    AccountField.cbuCvu => BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      singleLineLabel: true,
      displayWidget: BullTextLink(
        text: bullShortIdentifier(value),
        semanticsLabel: '$label: ${bullShortIdentifier(value)}',
        textAlign: TextAlign.end,
        copyValue: value,
        copiedMessage: loc.copiedToClipboard,
        onLongPressHint: loc.copyDialogButton,
        onTap: () => BullIdentifierSheet.show(
          context,
          title: label,
          value: value,
          copyLabel: loc.copyDialogButton,
          copiedMessage: loc.copiedToClipboard,
        ),
      ),
    ),
  };
}

/// The payout rows of a recipient: its payout method, name and first
/// account detail.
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
    if (account != null) _accountRow(context, account),
  ];
}

/// A payment's recipient rows (prototype `ex-pay-review`): who is paid,
/// then how. The name and label show only when set, and the label not when
/// the rail already shows it as the name (bill payments and bank transfers
/// fall back to it).
List<Widget> payRecipientReviewRows(
  BuildContext context, {
  required ReadyRecipient recipient,
}) {
  final chosen = recipient.chosen.recipient;
  final details = chosen.onRail;
  final account = details.accountRows.firstOrNull;
  final name = details.displayName?.trim();
  final label = chosen.label?.trim();
  return [
    if (name != null && name.isNotEmpty)
      BullDetailsTableItem(
        label: context.loc.payRecipientName,
        displayValue: name,
        mutedLabel: true,
      ),
    if (label != null && label.isNotEmpty && label != name)
      BullDetailsTableItem(
        label: context.loc.payRecipientLabel,
        displayValue: label,
        mutedLabel: true,
      ),
    if (account != null) _accountRow(context, account),
    BullDetailsTableItem(
      label: context.loc.payPaymentMethod,
      displayValue: recipient.rail.label(context),
      mutedLabel: true,
    ),
  ];
}

/// The payout rows of an [order] made earlier, from what the exchange keeps
/// of its recipient.
List<Widget> orderRecipientRows(
  BuildContext context, {
  required FiatPaymentOrder order,
  required String methodLabel,
  required String nameLabel,
}) {
  final loc = context.loc;
  final (method, field) = switch (order.payoutMethod) {
    OrderPaymentMethod.eTransfer => (
      loc.recipientsTypeInteracEmail,
      AccountField.email,
    ),
    OrderPaymentMethod.billPayment => (
      loc.recipientsTypeBillPayment,
      AccountField.accountNumber,
    ),
    OrderPaymentMethod.bankTransfer => (
      loc.recipientsTypeBankTransfer,
      AccountField.bankAccount,
    ),
    OrderPaymentMethod.sepa => (loc.recipientsTypeSepa, AccountField.iban),
    OrderPaymentMethod.ibanCrc => (
      loc.recipientsTypeSinpeIbanCrc,
      AccountField.iban,
    ),
    OrderPaymentMethod.ibanUsd => (
      loc.recipientsTypeSinpeIbanUsd,
      AccountField.iban,
    ),
    OrderPaymentMethod.sinpe => (
      loc.recipientsTypeSinpeMovil,
      AccountField.phone,
    ),
    OrderPaymentMethod.eTransferArs => (
      loc.recipientsTypeBankAccountAr,
      AccountField.cbuCvu,
    ),
    // One method for several kinds of account.
    final method => (method.value, AccountField.bankAccount),
  };
  final account =
      order.beneficiaryAccountNumber ?? order.beneficiaryETransferAddress;
  return [
    BullDetailsTableItem(
      label: methodLabel,
      displayValue: method,
      mutedLabel: true,
    ),
    if (orderRecipientName(order) case final name? when name.trim().isNotEmpty)
      BullDetailsTableItem(
        label: nameLabel,
        displayValue: name,
        mutedLabel: true,
      ),
    if (account != null && account.isNotEmpty)
      _accountRow(context, AccountRow(field, account)),
  ];
}

String? orderRecipientName(FiatPaymentOrder order) =>
    order.beneficiaryName ?? order.beneficiaryLabel;

/// Under the bitcoin amount to send from another wallet: the [fiat] it pays,
/// and who gets it when the recipient has a [name].
String payoutForRecipient(BuildContext context, String fiat, String? name) =>
    name == null || name.trim().isEmpty
    ? context.loc.exchangeReviewFor(fiat)
    : context.loc.exchangePayinExternalForRecipient(fiat, name);

/// The payout row of an order that credits the user's [currency] balance.
Widget balanceReviewRow(BuildContext context, FiatCurrency currency) =>
    BullDetailsTableItem(
      label: context.loc.sellPayoutRecipient,
      mutedLabel: true,
      displayValue: reviewBalanceLabel(context, currency),
    );

/// The payin amount in sats of [order].
int payinAmountSat(Order order) => ConvertAmount.btcToSats(order.payinAmount);

String reviewBalanceLabel(BuildContext context, FiatCurrency currency) =>
    switch (currency) {
      FiatCurrency.cad => context.loc.sellCadBalance,
      FiatCurrency.crc => context.loc.sellCrcBalance,
      FiatCurrency.eur => context.loc.sellEurBalance,
      FiatCurrency.usd => context.loc.sellUsdBalance,
      FiatCurrency.mxn => context.loc.sellMxnBalance,
      FiatCurrency.ars => context.loc.sellArsBalance,
      FiatCurrency.cop => context.loc.sellCopBalance,
    };

(String, String)? payinReviewRate(BuildContext context, Order order) {
  final (amount, currency) = switch (order) {
    SellOrder(:final exchangeRateAmount, :final exchangeRateCurrency) ||
    FiatPaymentOrder(
      :final exchangeRateAmount,
      :final exchangeRateCurrency,
    ) => (exchangeRateAmount, exchangeRateCurrency),
    _ => (null, null),
  };
  return amount == null
      ? null
      : (
          context.loc.sellExchangeRate,
          FormatAmount.fiat(amount, currency ?? order.payoutCurrency),
        );
}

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

/// Name the source without exposing the internal wallet ID.
Widget payinWalletRow(
  BuildContext context, {
  required String label,
  required PayinSource source,
  required String secureBitcoinWallet,
  required String instantPayments,
}) => BullDetailsTableItem(
  label: label,
  mutedLabel: true,
  displayValue: switch (source) {
    PayinFromAppWallet(label: final name?) when name.trim().isNotEmpty => name,
    PayinFromAppWallet(isDefault: true, :final rail) =>
      rail == BtcNetwork.liquid ? instantPayments : secureBitcoinWallet,
    PayinFromAppWallet(:final rail) => _reviewRailLabel(context, rail),
    PayinFromExternal(:final rail) => context.loc.sellFromExternalWallet(
      _reviewRailLabel(context, rail),
    ),
  },
);

String _reviewRailLabel(BuildContext context, BtcNetwork rail) =>
    switch (rail) {
      BtcNetwork.bitcoin => context.loc.sellBitcoinOnChain,
      BtcNetwork.liquid => context.loc.sellLiquidNetwork,
      BtcNetwork.lightning => context.loc.sellLightningNetwork,
    };
