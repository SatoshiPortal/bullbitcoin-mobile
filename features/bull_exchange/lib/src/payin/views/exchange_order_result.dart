import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:intl/intl.dart';
import 'package:primitives/primitives.dart';

import '../../exchange_l10n.dart';

/// A result handed off to an order's long-lived details without claiming an
/// Exchange payout settled before its own status says so.
class ExchangeOrderResult extends StatelessWidget {
  final Order order;
  final String title;
  final String status;
  final String amount;
  final String? unit;
  final String? fiat;
  final BullAmountSign sign;
  final VoidCallback onClose;
  final Widget? message;
  final Widget? footer;

  const ExchangeOrderResult({
    super.key,
    required this.order,
    required this.title,
    required this.status,
    required this.amount,
    required this.sign,
    required this.onClose,
    this.unit,
    this.fiat,
    this.message,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final visible = exchangeDetailsAmountsVisible(context);
    return BullPageShell(
      title: title,
      onAction: onClose,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullAmountHero(
            amount: visible
                ? amount
                : BullUiLocalizations.of(context).amountHidden,
            unit: unit,
            fiat: visible ? fiat : null,
            sign: visible ? sign : BullAmountSign.none,
            status: status,
          ),
          const Gap(BullSpacing.lg),
          BullDetailsTable(
            framed: false,
            items: [
              BullDetailsTableItem(
                label: loc.detailsDate,
                mutedLabel: true,
                displayValue: DateFormat.yMMMd(bullDateLocale(context))
                    .add_jm()
                    .format(order.createdAt.toLocal()),
              ),
              if (order.orderId.trim().isNotEmpty)
                BullDetailsTableItem(
                  label: loc.detailsOrderId,
                  mutedLabel: true,
                  displayWidget: BullCopyValue(
                    value: order.orderId,
                    copyLabel: loc.copyDialogButton,
                    semanticsLabel: loc.detailsOrderId,
                    textAlign: TextAlign.end,
                    copiedMessage: loc.copiedToClipboard,
                  ),
                ),
            ],
          ),
          if (message case final content?) ...[
            const Gap(BullSpacing.md),
            content,
          ],
        ],
      ),
      footer: footer,
    );
  }
}

bool exchangeDetailsAmountsVisible(BuildContext context) {
  final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
  return snapshot != null && snapshot.isReady && !snapshot.hideAmounts;
}

String exchangeDetailsFiat(BuildContext context, double amount, String code) =>
    switch (code) {
      'CAD' || 'USD' => NumberFormat.currency(
        locale: bullDateLocale(context),
        name: code,
        symbol: code == 'CAD' ? r'C$' : r'US$',
      ).format(amount),
      _ => NumberFormat.simpleCurrency(
        locale: bullDateLocale(context),
        name: code,
      ).format(amount),
    };

String exchangeDetailsBitcoin(
  BuildContext context,
  double btc, {
  BitcoinUnit unit = BitcoinUnit.sats,
}) => unit == BitcoinUnit.sats
    ? NumberFormat.decimalPattern(bullDateLocale(context))
          .format(ConvertAmount.btcToSats(btc))
    : (NumberFormat.decimalPattern(
        bullDateLocale(context),
      )..maximumFractionDigits = 8).format(btc);
