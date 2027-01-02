import 'package:address_view/payment_destination.dart';
import 'package:bull_exchange/src/buy/buy_payout_method_label.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show
        BuyInvoiceExpired,
        BuyInvoiceFraction,
        BuyLnurlUnsupported,
        BuyPayoutOwner,
        BuyPayoutWallet;
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeOrderBalanceChoice, ExchangeOrderBalanceRole;
import 'package:primitives/primitives.dart' show Failure;

/// Send to: one of the user's wallets, or a destination somewhere else and
/// whose it is.
class PayoutDestinationFields extends StatelessWidget {
  const PayoutDestinationFields({
    super.key,
    required this.wallets,
    required this.selected,
    required this.text,
    required this.owner,
    required this.onWallet,
    required this.onText,
    required this.onOwner,
    this.onValidated,
    this.refusal,
    this.enabled = true,
  });

  final List<BuyPayoutWallet> wallets;

  /// Null sends to what [text] names.
  final BuyPayoutWallet? selected;
  final String text;

  /// Null when whose it is isn't asked.
  final BuyPayoutOwner? owner;

  /// Why [text] can't be paid.
  final Failure? refusal;
  final bool enabled;
  final ValueChanged<BuyPayoutWallet?> onWallet;
  final ValueChanged<String> onText;
  final ValueChanged<PaymentDestination?>? onValidated;
  final ValueChanged<BuyPayoutOwner> onOwner;

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final owner = this.owner;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExchangeOrderBalanceChoice<BuyPayoutWallet?>(
          role: ExchangeOrderBalanceRole.sendTo,
          value: selected,
          choices: [
            for (final wallet in wallets)
              (
                value: wallet,
                label: wallet.displayLabel(context),
                subtitle: buyPayoutMethodLabel(context, wallet.rail),
                leading: null,
                dividerBefore: false,
              ),
            (
              value: null,
              label: loc.buyExternalWallet,
              subtitle: null,
              leading: null,
              dividerBefore: true,
            ),
          ],
          onChanged: enabled ? onWallet : null,
        ),
        if (selected == null) ...[
          const Gap(BullSpacing.xs),
          PaymentDestinationField(
            value: text,
            label: loc.buyExternalNetworks,
            hint: loc.buyExternalHint,
            acceptedTypes: PaymentDestinationType.values.toSet(),
            // The exchange pays Lightning addresses, not LNURL codes.
            allowLnurl: false,
            enabled: enabled,
            error: switch (refusal) {
              null => null,
              BuyLnurlUnsupported() => loc.buyLnurlUnsupported,
              BuyInvoiceExpired() => loc.buyInvoiceExpired,
              BuyInvoiceFraction() => loc.buyInvoiceFraction,
              _ => loc.buyExternalInvalid,
            },
            onChanged: onText,
            onValidated: onValidated,
          ),
          if (owner != null) ...[
            BullSwitchField(
              label: loc.buyOwnWallet,
              value: owner.isUser,
              onChanged: enabled
                  ? (isUser) => onOwner(
                      BuyPayoutOwner(isUser: isUser, name: owner.name),
                    )
                  : null,
            ),
            if (!owner.isUser)
              BullInputText(
                label: loc.buyOwnerFullName,
                value: owner.name,
                maxLines: 1,
                disabled: !enabled,
                onChanged: (name) =>
                    onOwner(BuyPayoutOwner(isUser: false, name: name)),
              ),
          ],
        ],
      ],
    );
  }
}
