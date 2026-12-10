import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show Builder;

class ReceiveLightningQrFrame extends StatelessWidget {
  const ReceiveLightningQrFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _LightningQrFixture(),
  );
}

class _LightningQrFixture extends StatelessWidget {
  const _LightningQrFixture();

  static const _invoice = 'lnbc-demo-invoice-not-payable';
  static const _totalFee = (sats: 225, fiat: '0.22 USD');

  Widget _showAmounts(Widget child) => BullAmountScope(
    snapshot: const BullAmountSnapshot(
      unit: .sats,
      hideAmounts: false,
      isReady: true,
    ),
    writeUnit: (_) async => true,
    child: child,
  );

  @override
  Widget build(BuildContext context) => _showAmounts(
    ReceiveFixtureScaffold(
      selectedMethod: 'Lightning',
      backEntryId: 'receive-lightning-amount',
      child: ReceiveQrFixture(
        payload: _invoice,
        isLightning: true,
        caption: 'Lightning invoice · 25,000 sats',
        invoice: const ReceiveInvoiceData(
          amount: (sats: receiveFixtureSats, fiat: '25.00 USD'),
          amountLabel: 'Amount',
          fees: _totalFee,
          feesLabel: 'Fees',
          net: (sats: 24775, fiat: '24.78 USD'),
          netLabel: 'You receive',
          editLabel: 'Edit amount',
          feeDetailsLabel: 'Fee details',
          noteLabel: 'Message',
          note: 'Lunch',
        ),
        onEditAmount: () {
          if (context.canPop()) {
            AtlasLink.back(context);
          } else {
            AtlasLink.open(context, 'receive-lightning-amount');
          }
        },
        onShowFees: () => BullBottomSheet.show<void>(
          context: context,
          child: Builder(
            builder: (context) => _showAmounts(
              ReceiveFeesSection(
                title: 'Fees',
                onClose: () => Navigator.of(context).pop(),
                pending: false,
                fees: const [
                  (label: 'Total fee', amount: _totalFee),
                  (label: 'Network fee', amount: (sats: 150, fiat: '0.15 USD')),
                  (label: 'Swap fee', amount: (sats: 75, fiat: '0.07 USD')),
                ],
                explanation: 'This fee will be deducted from the amount sent',
                referenceLabel: 'Transfer',
                reference: 'demo-swap',
                copyLabel: 'Copy',
                onCopyReference: () => copyReceiveFixture(context, 'demo-swap'),
              ),
            ),
          ),
        ),
        disclosure: const BullDisclosureLink(
          label: 'Payments will be converted to Liquid L-BTC (not BTC). Learn more.',
          semanticLabel: 'Open Liquid Bitcoin risk disclosure',
          title: 'Instant Payments Wallet Liquid Bitcoin Risk Disclosure',
          body: 'These payments settle in Liquid Bitcoin (L-BTC), not on the Bitcoin network.',
          closeLabel: 'Close',
        ),
      ),
    ),
  );
}
