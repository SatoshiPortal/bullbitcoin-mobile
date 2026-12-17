import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart' show bullDateAndTime;
import 'package:bull_ui/pages.dart';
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
      final hidden = demo.hideAmounts;
      final id = GoRouterState.of(context).uri.queryParameters['payment'];
      final payment = spDemoPayments.firstWhere(
        (payment) => payment.id == id,
        orElse: () => spDemoPayments.last,
      );
      final date = spDemoPaymentDate(payment, demo.clock);
      return SpTransactionPage(
        title: 'Incoming payment',
        isIncoming: true,
        isVerificationFailed: false,
        status: 'Verifying',
        statusLabel: 'Status',
        amount: hidden
            ? '**'
            : MaterialLocalizations.of(context).formatDecimal(payment.sats),
        unit: 'SATS',
        fiat: hidden ? null : demoWalletQuote(payment.sats, demo.currency),
        hideSign: hidden,
        topRows: [
          if (date != null)
            SpTransactionTextRow(
              label: 'Date',
              value: bullDateAndTime(context, date),
            ),
        ],
        rows: [
          const SpTransactionTextRow(
            label: 'Network',
            value: 'Silent Payments',
            singleLineLabel: true,
          ),
          SpTransactionTextRow(
            label: 'Block',
            value: '${payment.height}',
            singleLineLabel: true,
          ),
        ],
        transactionIdLabel: 'Transaction ID',
        transactionId: SpTransactionIdentifier(
          title: 'Transaction ID',
          value: payment.id,
          copyLabel: 'Copy',
          copiedMessage: 'Copied to clipboard',
          explorerLabel: 'View in explorer',
          onExplorer: () {},
          shareLabel: 'Share',
          onShare: () {},
        ),
        onOpenValidation: () =>
            AtlasLink.open(context, 'tools-sp-header-validation'),
        showBackButton: true,
        onClose: () =>
            AtlasLink.back(context, fallbackEntryId: 'tools-sp-wallet-detail'),
      );
    },
  );
}
