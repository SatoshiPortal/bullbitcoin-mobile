import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

class ReceiveLightningQrFrame extends StatelessWidget {
  const ReceiveLightningQrFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _buildInvoice);
  static const _networkFee = 150;
  static const _reference = 'yM7sSpVKtFJ2';

  Widget _buildInvoice(BuildContext context) {
    final extra = GoRouterState.of(context).extra;
    final draft = extra is ReceiveLightningDraft
        ? extra
        : (
            sats: receiveFixtureSats,
            note: 'Lunch',
            entryWallet: ReceiveEntryWallet.liquid,
          );
    final payload = receiveInvoicePayload(draft.sats);
    final highFees = AtlasFixtureVariants.of(context, entry.id) == 'high-fees';
    // A fixed network charge plus the provider's proportional fee, rounded up.
    final swapFee = highFees
        ? (draft.sats * 6 / 100).ceil()
        : (draft.sats / 400).ceil();
    final totalFee = _networkFee + swapFee;
    final totalPercent = (totalFee * 100 / draft.sats).toStringAsFixed(2);
    final providerPercent = (swapFee * 100 / draft.sats).toStringAsFixed(2);

    return receiveFixtureScaffold(
      context,
      method: 'Lightning',
      entryWallet: draft.entryWallet,
      backEntryId: 'receive-lightning',
      child: ReceiveQrPage(
        isLightning: true,
        qrPayload: payload,
        enlargeLabel: 'Enlarge the QR code',
        addressLabel: 'Invoice',
        addressText: payload,
        warningId: '$_reference:${draft.sats}:$totalFee',
        warnings: [
          if (totalFee * 100 > draft.sats * 5)
            (
              title: 'High fee warning',
              description:
                  'Total fee is $totalPercent% of the amount you are receiving',
            ),
          if (swapFee > (draft.sats / 100).ceil())
            (
              title: 'Swap provider fee is high',
              description:
                  'The swap provider charges $providerPercent% of the amount, more than usual.',
            ),
        ],
        showInvoiceAnywayLabel: 'Show invoice anyway',
        copyAddressLabel: 'Copy',
        address: ReceiveInvoicePreview(
          data: payload,
          title: 'Invoice',
          copyLabel: 'Tap to copy',
          copiedMessage: 'Copied to clipboard',
          clipboardText: payload,
        ),
        onOpenAddress: () => ReceiveInvoicePreview.showDetail(
          context,
          data: payload,
          title: 'Invoice',
          copyLabel: 'Tap to copy',
          copiedMessage: 'Copied to clipboard',
          clipboardText: payload,
        ),
        onCopyAddress: () => copyReceiveFixture(context, payload),
        onEnlarge: () => showReceiveFixtureQr(
          context,
          data: payload,
          caption: 'Lightning invoice · ${FormatAmount.sats(draft.sats)}',
        ),
        amountLabel: 'Amount',
        invoice: ReceiveInvoiceData(
          amount: receiveFixtureAmount(draft.sats),
          amountLabel: 'Amount',
          fees: receiveFixtureAmount(totalFee),
          feesLabel: 'Fees',
          net: receiveFixtureAmount(draft.sats - totalFee),
          netLabel: 'You receive',
          editLabel: 'Edit amount',
          feeDetailsLabel: 'Fee details',
          noteLabel: 'Message',
          note: draft.note,
        ),
        onEditAmount: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.replace(
              AtlasLink.locationOf('receive-lightning'),
              extra: draft.entryWallet,
            );
          }
        },
        onShowFees: () => ReceiveFeesSection.show(
          context,
          child: AtlasAmountPreferences(
            child: Builder(
              builder: (sheetContext) => ReceiveFeesSection(
                title: 'Fees',
                onClose: () => Navigator.of(sheetContext).pop(),
                pending: false,
                fees: [
                  (label: 'Total fee', amount: receiveFixtureAmount(totalFee)),
                  (
                    label: 'Network fee',
                    amount: receiveFixtureAmount(_networkFee),
                  ),
                  (label: 'Swap fee', amount: receiveFixtureAmount(swapFee)),
                ],
                explanation: 'This fee will be deducted from the amount sent',
                referenceLabel: 'Swap',
                reference: _reference,
                copyLabel: 'Copy',
                onCopyReference: () =>
                    copyReceiveFixture(sheetContext, _reference),
              ),
            ),
          ),
        ),
        disclosure: const ReceiveLiquidDisclosure(
          label: 'Payments will be converted to Liquid L-BTC (not BTC). Learn more.',
          semanticLabel: 'Open Liquid Bitcoin risk disclosure',
          title: 'Instant Payments Wallet Liquid Bitcoin Risk Disclosure',
          body: atlasLiquidRiskDisclosureBody,
          closeLabel: 'Close',
        ),
      ),
    );
  }
}

const atlasLiquidRiskDisclosureBody = '''
The funds in the Instant Payment Wallet are not "real" Bitcoin. They are Liquid Network Bitcoin (L-BTC), a Bitcoin-backed token which exists on a separate ledger called a "sidechain".

Each Liquid Bitcoin is backed 1:1 by real Bitcoin using a transparent peg mechanism maintained by a federation of 15 companies. The Bitcoin reserves held by the Liquid Federation are fully auditable, and anybody can verify that every Liquid Bitcoin is backed by a real Bitcoin.

Keeping money on the Liquid Network is much safer than using a traditional custodial wallet or an exchange. However, holding your money as Liquid Bitcoin in the Instant Bitcoin Payments wallet is far less secure than holding it as real Bitcoin in the Secure Bitcoin Wallet.

Liquid Network payments are faster, cheaper and more private than regular Bitcoin payments. You have full self-custody of the Liquid Bitcoin assets in the Instant Payments Wallet and you don't need any permission from anyone to send and receive payments.

You are fully and exclusively responsible for securing access to your wallet backup, without which nobody can restore access to your Liquid Bitcoin assets.

The real-world value of the L-BTC depends on your ability to redeem them for real Bitcoin, which in turn depends on swap providers that are members of the Liquid Network, which in turn depends on the Liquid Network federation never being compromised or shut down.

In other words, in the event that Liquid Network federation members become unable or unwilling to redeem your Liquid Bitcoin for real Bitcoin, the value of L-BTC tokens would become worthless.

> Recommendation
> Only keep small amounts in the Instant Payments Wallet. Keep your savings in the Secure Bitcoin Wallet or in an imported hardware wallet.

## What is the Instant Payments Wallet?

Every time you receive a Lightning Network payment with the Instant Payment Wallet, the sender's funds are actually received by a 3rd party swap provider, converted to Liquid Bitcoin and sent to your wallet.

Every time you send a Lightning Network payment with this wallet, you are actually sending a Liquid Bitcoin payment to a 3rd party swap provider which converts them to real Bitcoin on the Lightning Network and sends a Lightning Network payment to the recipient.

These swaps are fully non-custodial and trustless, meaning that there is no way for the swap provider to steal your funds. Bull Bitcoin is not involved in making those swap transactions and does not require or store any personal information.

## What should I do with this wallet?

The Instant Payments Wallet is designed for you to be able to receive Bitcoin payments (or buying Bitcoin) and send Bitcoin payments (or sell Bitcoin) on a day-to-day basis without paying Bitcoin network fees.

If you are a merchant or you are accumulating Bitcoin, use this wallet to receive payments below 0.01 BTC and, once you have accumulated over 0.01 BTC, transfer those Bitcoins to the Secure Bitcoin Wallet or any other self-custodial Bitcoin wallet.

If you want to spend your Bitcoin, transfer a small amount in the Instant Payment Wallet and use it to pay for your expenses. When you run out of funds in the Instant Payments Wallet, simply refill it.

## What is auto-swap and how does it work?

Auto-swap, also called Auto-Transfer, is a feature invented by Bull Bitcoin which automatically converts Liquid Network Bitcoin (L-BTC) to Bitcoin (BTC) once the L-BTC amount in your wallet reaches a defined threshold.

Auto-swap is enabled by default:

- **Maximum Instant Wallet balance:** 0.005 BTC
- **Target balance after auto-swap:** 0.0025 BTC
- **Minimum transfer amount:** 0.0025 BTC

When your balance reaches 0.005 BTC, a transfer will be initiated as soon as you open the app and any funds in excess of 0.0025 BTC will be converted from L-BTC to BTC.

### Example

If you have 0.006 L-BTC and auto-swap is enabled, a transfer of 0.0035 L-BTC will be initiated and your remaining L-BTC will be 0.0025 L-BTC, and your BTC balance will be increased by 0.0035 BTC.

## How do I fund or withdraw L-BTC from the Instant Bitcoin Wallet?

To fund the wallet with "real" Bitcoin, click "Receive" and select "Lightning Network". To withdraw L-BTC, click "Send" and paste a Lightning invoice.

## How does the backup work?

The Instant Bitcoin Wallet uses the same backup seed words as the Secure Bitcoin Wallet. You only need one backup for both wallets.

## Should I use the Instant Payments wallet instead of a non-custodial Lightning Network Wallet?

Using a non-custodial Lightning Network wallet such as Phoenix Wallet will give you a higher degree of security. Because you will have to deal with Lightning Network channel management, it may be less convenient and harder to use.

Because Lightning channels require on-chain transactions to be opened and closed, and because you will likely need to pay a fee to Lightning service providers, it may in some cases be more expensive to use a fully non-custodial Lightning wallet.

If you are able and willing to use a fully non-custodial pure Lightning wallet, we highly recommend you try Phoenix Wallet.

## What are the transaction fees?

Each payment in and out of the Instant Payments Wallet implies two Liquid Network transactions. These are typically very small and should be around 0.00000050 BTC (50 sats).

If you are receiving or sending Lightning Network payments with the Secure Bitcoin Wallet, you will have to pay for two on-chain Bitcoin transactions every payment, which can be quite expensive.

In addition, the swap provider may also charge swap fees. At the moment, the swap provider (Boltz) charges the following fees:

- **Receiving Lightning Network payments in the Instant Payment Wallet:** 0.25%
- **Sending Lightning Network payments from the Instant Payment Wallet:** 0.1%
- **Receiving Lightning Network payments in the Secure Bitcoin Wallet:** 0.5%
- **Sending Lightning Network payments from the Secure Bitcoin Wallet:** 0.1%''';
