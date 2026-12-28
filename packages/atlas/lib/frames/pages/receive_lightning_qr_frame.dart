import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveFeeKind,
        ReceiveFeeReferenceKind,
        ReceiveFeeWarning,
        ReceiveFeeWarningKind,
        ReceiveFeesSection,
        ReceiveInvoiceData,
        ReceiveInvoicePreview,
        ReceiveLiquidDisclosure,
        ReceiveNetworkMethod,
        ReceiveQrPage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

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
    final variant = AtlasFixtureVariants.of(context, entry.id);
    final fixture = extra is ReceiveLightningDraft
        ? extra
        : (
            sats: receiveFixtureSats,
            note: 'Lunch',
            entryWallet: ReceiveEntryWallet.instant,
          );
    // Fixed quotes: provider 0.25% plus the network fee, high provider fee at
    // 6%, and a 1,000-sat invoice whose total fee is 15.3% of the amount.
    final (sats, swapFee, totalFee, netSats, warnings) = switch (variant) {
      'high-fees' => (
        fixture.sats,
        1500,
        1650,
        23350,
        const <ReceiveFeeWarning>[
          (kind: ReceiveFeeWarningKind.highTotalFee, percent: 6.6),
          (kind: ReceiveFeeWarningKind.highProviderFee, percent: 6.0),
        ],
      ),
      'minimum' => (
        1000,
        3,
        153,
        847,
        const <ReceiveFeeWarning>[
          (kind: ReceiveFeeWarningKind.highTotalFee, percent: 15.3),
        ],
      ),
      _ => (fixture.sats, 63, 213, 24787, const <ReceiveFeeWarning>[]),
    };
    final draft = (
      sats: sats,
      note: fixture.note,
      entryWallet: fixture.entryWallet,
    );
    final payload = receiveInvoicePayload(draft.sats);

    return receiveFixtureScaffold(
      context,
      method: ReceiveNetworkMethod.lightning,
      entryWallet: draft.entryWallet,
      backEntryId: 'receive-lightning',
      child: ReceiveQrPage(
        isLightning: true,
        qrPayload: payload,
        addressText: payload,
        warningId: '$_reference:${draft.sats}:$totalFee',
        warnings: warnings,
        address: ReceiveInvoicePreview(data: payload, clipboardText: payload),
        onOpenAddress: () => ReceiveInvoicePreview.showDetail(
          context,
          data: payload,
          clipboardText: payload,
        ),
        onCopyAddress: () => copyReceiveFixture(context, payload),
        invoice: ReceiveInvoiceData(
          amount: receiveFixtureAmount(draft.sats),
          fees: receiveFixtureAmount(totalFee),
          net: receiveFixtureAmount(netSats),
          note: draft.note,
        ),
        onEditAmount: () =>
            AtlasLink.back(context, fallbackEntryId: 'receive-lightning'),
        onShowFees: () => ReceiveFeesSection.show(
          context,
          child: Builder(
            builder: (sheetContext) => ReceiveFeesSection(
              onClose: () => Navigator.of(sheetContext).pop(),
              pending: false,
              total: receiveFixtureAmount(totalFee),
              transferFeePercent: variant == 'high-fees' ? 6 : 0.25,
              fees: [
                (
                  kind: ReceiveFeeKind.transfer,
                  amount: receiveFixtureAmount(swapFee),
                ),
                (
                  kind: ReceiveFeeKind.network,
                  amount: receiveFixtureAmount(_networkFee),
                ),
              ],
              referenceKind: ReceiveFeeReferenceKind.swapId,
              reference: _reference,
              onCopyReference: () =>
                  copyReceiveFixture(sheetContext, _reference),
            ),
          ),
        ),
        disclosure: const ReceiveLiquidDisclosure(),
      ),
    );
  }
}
