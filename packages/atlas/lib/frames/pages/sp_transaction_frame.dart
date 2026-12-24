import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:silent_pages/silent_pages.dart'
    show
        SpTransactionDirectionDisplay,
        SpTransactionPage,
        SpTransactionStatusDisplay;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class SpTransactionFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpTransactionFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'tools-sp-wallet-detail',
    builder: (context) {
      final demo = AtlasWalletScope.of(context);
      final id = GoRouterState.of(context).uri.queryParameters['payment'];
      final payment = spDemoPayments.firstWhere(
        (payment) => payment.id == id,
        orElse: () => spDemoPayments.last,
      );
      return SpTransactionPage(
        direction: SpTransactionDirectionDisplay.receive,
        status: SpTransactionStatusDisplay.confirmedUnverified,
        amountSat: payment.sats,
        hideAmounts: demo.hideAmounts,
        fiat: demoWalletQuote(payment.sats, demo.currency),
        timestamp: spDemoPaymentDate(payment, demo.clock),
        txId: payment.id,
        blockHeight: payment.height,
        onExplorer: () {},
        onShare: () {},
        onOpenValidation: () =>
            AtlasLink.open(context, 'tools-sp-header-validation'),
        showBackButton: true,
        onClose: () =>
            AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
      );
    },
  );
}
