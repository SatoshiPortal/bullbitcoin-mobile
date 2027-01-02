import 'dart:async';

import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/payout_change/payout_change_router.dart';
import 'package:bull_exchange/src/widgets/exchange_bitcoin_hero.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter/services.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// Opens the code of a purchase paid out as a Lightning voucher on a page of
/// its own, for a Lightning wallet to claim. [order] has a code.
Future<void> openVoucherClaim(BuildContext context, BuyOrder order) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => VoucherClaimView(order: order),
      ),
    );

class VoucherClaimView extends StatelessWidget {
  const VoucherClaimView({super.key, required this.order});

  final BuyOrder order;

  /// The code no longer pays once the bitcoin goes elsewhere.
  Future<void> _changePayout(BuildContext context) async {
    final changed = await PayoutChangeNavigation.open(context, order.orderId);
    if (changed && context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final code = order.lnUrl ?? '';
    final expiresAt = order.lightningVoucherExpiresAt;
    void copy() {
      unawaited(Clipboard.setData(ClipboardData(text: code)));
      BullSnackBar.show(context, message: context.loc.copiedToClipboard);
    }

    return BullPageShell(
      title: context.loc.buyClaimTitle,
      onAction: () => Navigator.of(context).pop(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExchangeBitcoinHero(
            btc: order.payoutAmount,
            unit:
                BullAmountScope.maybeOf(context)?.snapshot.unit ??
                BitcoinUnit.sats,
            fiat: context.loc.buyClaimScan,
          ),
          const Gap(BullSpacing.lg),
          Center(
            child: BullQrCode(
              data: code,
              size: 200,
              semanticsLabel: context.loc.buyClaimScan,
            ),
          ),
          const Gap(BullSpacing.md),
          AddressViewer(code),
          if (expiresAt != null) ...[
            const Gap(BullSpacing.sm),
            Text(
              context.loc.buyClaimExpires(
                bullDateAndTime(context, expiresAt.toLocal()),
              ),
              textAlign: TextAlign.center,
              style: context.bullType.caption.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ],
        ],
      ),
      footer: BullActionStack(
        primaryLast: true,
        primary: BullStackAction(
          label: context.loc.buyClaimCopy,
          onPressed: copy,
        ),
        secondary: [
          if (order.canChangePayout)
            BullStackAction(
              label: context.loc.payoutChangeOther,
              onPressed: () => unawaited(_changePayout(context)),
            ),
        ],
      ),
    );
  }
}
