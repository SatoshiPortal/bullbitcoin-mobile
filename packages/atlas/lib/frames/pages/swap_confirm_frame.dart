import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart'
    show SwapConfirmPage, SwapFeeLineKind;
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

class SwapConfirmFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapConfirmFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'move-swap',
    builder: (context) {
      final extra = GoRouterState.of(context).extra;
      final quote = extra is SwapQuoteFixture ? extra : swapDemoInternalQuote;
      final hero = quote.external ? quote.lockupAmount : quote.credit;
      return SwapConfirmPage(
        external: quote.external,
        amount: FormatAmount.sats(quote.amount),
        conversion: quote.conversion,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'move-swap'),
        internalReview: (
          amountSats: hero,
          unit: BitcoinUnit.sats,
          fiat: (currency: 'CAD', rate: swapDemoCadPerBitcoin),
          fromWalletName: quote.fromLabel,
          debitSats: quote.debit,
          destinationWalletName: quote.destinationWallet,
          id: 'demo-btc-liquid',
          fees: (
            rows: quote.feeItems,
            totalSats: quote.totalFees,
            afterTotal: [
              (kind: SwapFeeLineKind.originalFunding, sats: quote.lockupAmount),
              (kind: SwapFeeLineKind.totalDebit, sats: quote.debit),
              (
                kind: quote.external
                    ? SwapFeeLineKind.receiveAmount
                    : SwapFeeLineKind.expectedCredit,
                sats: quote.credit,
              ),
            ],
            transferFeePercent: SwapQuoteFixture.providerFeePercent,
          ),
          warnings: const [],
        ),
        reviewDestination: switch (quote.externalAddress) {
          final address? => (
            address: address,
            onShare: () {},
            onExplorer: () {},
          ),
          null => null,
        },
        // The app reaches the details through TransactionsNavigation, which
        // picks its route from a private target at run time, so no generated
        // link can resolve it. The location is the manifest's own.
        onAction: () => context.go(
          Uri(
            path: AtlasLink.locationOf(
              'activity-swap',
              pathParameters: {'swapId': 'demo-btc-liquid'},
            ),
            queryParameters: {
              'walletId': quote.fromWalletId,
              'returnHome': 'true',
              if (MediaQuery.disableAnimationsOf(context) ||
                  MediaQuery.reduceMotionOf(context))
                'view': 'details',
            },
          ).toString(),
          extra: quote,
        ),
      );
    },
  );
}
