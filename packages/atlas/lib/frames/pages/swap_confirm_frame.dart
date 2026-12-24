import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:swap_pages/swap_pages.dart' show SwapConfirmPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;
import 'package:primitives/primitives.dart' show FormatAmount;

class SwapConfirmFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapConfirmFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'move-swap',
    builder: (context) {
      final extra = GoRouterState.of(context).extra;
      final quote = extra is SwapQuoteFixture
          ? extra
          : const SwapQuoteFixture();
      final hero = quote.external ? quote.lockupAmount : quote.credit;
      final transferLabel = quote.external ? 'External Swap' : 'Internal Swap';
      return SwapConfirmPage(
        title: 'Confirm Swap',
        transferLabel: transferLabel,
        amount: FormatAmount.sats(quote.amount),
        conversion: quote.conversion,
        onBack: Navigator.canPop(context)
            ? () => Navigator.maybePop(context)
            : null,
        internalReview: (
          amount: bullSatsMagnitude(hero, .sats, bullDateLocale(context)),
          unit: 'SATS',
          amountsHidden: false,
          fiat: FormatAmount.fiat(
            hero * swapDemoCadPerBitcoin / 100000000,
            'CAD',
          ),
          qualifier: quote.external ? transferLabel : 'Expected credit',
          fromLabel: 'From ${quote.fromLabel}',
          debit: swapDemoDebit(quote.debit),
          toLabel: 'To',
          destination: quote.destinationWallet,
          idLabel: 'Transfer ID',
          id: 'demo-btc-liquid',
          copiedMessage: 'Copied to clipboard',
          feesLabel: 'Fees',
          fees: (
            title: 'Fee details',
            rows: quote.feeLines,
            total: (label: 'Total fees', value: swapDemoDebit(quote.totalFees)),
            afterTotal: [
              (
                label: 'Original funding',
                value: swapDemoDebit(quote.lockupAmount),
              ),
              (label: 'Total debit', value: swapDemoDebit(quote.debit)),
              quote.external
                  ? (
                      label: 'Receive Amount',
                      value: FormatAmount.sats(quote.credit),
                    )
                  : (
                      label: 'Expected credit',
                      value: swapDemoCredit(quote.credit),
                    ),
            ],
            explanation: 'Fee amounts shown are for this payment.',
          ),
          loadingLabel: 'Loading',
          warnings: [],
        ),
        reviewSign: quote.external ? .debit : .credit,
        reviewDestination: switch (quote.externalAddress) {
          final address? => (
            address: address,
            copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
            shareLabel: 'Share',
            onShare: () {},
            explorerLabel: 'View in explorer',
            onExplorer: () {},
          ),
          null => null,
        },
        actionLabel: 'Confirm',
        onAction: () => context.go(
          Uri.parse(
                AtlasLink.locationOf(
                  'activity-swap',
                  pathParameters: {'swapId': 'demo-btc-liquid'},
                ),
              )
              .replace(
                queryParameters: {
                  'walletId': quote.fromWalletId,
                  'returnHome': 'true',
                  if (MediaQuery.disableAnimationsOf(context) ||
                      MediaQuery.reduceMotionOf(context))
                    'view': 'details',
                },
              )
              .toString(),
          extra: quote,
        ),
      );
    },
  );
}
