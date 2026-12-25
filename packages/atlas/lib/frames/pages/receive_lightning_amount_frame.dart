import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart';
import 'package:atlas/viewer/atlas_amount_preview.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_pages/receive_pages.dart';

class ReceiveLightningAmountFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ReceiveLightningAmountFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _buildAmount);

  Widget _buildAmount(BuildContext context) {
    final extra = GoRouterState.of(context).extra;
    final draft = extra is ReceiveLightningDraft ? extra : null;
    final entryWallet = draft?.entryWallet ?? ReceiveEntryWallet.instant;
    final variant = AtlasFixtureVariants.of(context, entry.id);
    final (sats, warning) = switch (variant) {
      'empty' => (null, null),
      'below-min' => (500, ReceiveAmountLimitWarning.belowMinimum),
      'above-max' => (2000000, ReceiveAmountLimitWarning.aboveMaximum),
      _ => (draft?.sats ?? receiveFixtureSats, null),
    };
    void back() =>
        AtlasLink.back(context, fallbackEntryId: 'receive-lightning-qr');

    return receiveFixtureScaffold(
      context,
      method: ReceiveNetworkMethod.lightning,
      entryWallet: entryWallet,
      backEntryId: 'receive-lightning-qr',
      child: ReceiveAmountPage(
        amountInput: AtlasAmountPreview(
          key: ValueKey(variant),
          initialSat: sats,
          editable: true,
          builder: (controller) => ReceiveAmountField(
            controller:
                controller ?? (throw StateError('Missing preview controller')),
            readOnly: false,
            isLiquid: false,
            framed: false,
            hero: true,
            defaultCurrencyCode: 'USD',
            currencies: receiveQuotes,
            onEntryChanged: (_) {},
          ),
        ),
        limits: (min: 1000, max: 1000000),
        limitWarning: warning,
        arrivesAsLiquid: entryWallet.liquid,
        advancedSettings: const ReceiveSettingsFixture(),
        action: ReceiveAmountAction.createInvoice,
        onContinue: sats == null || warning != null ? null : back,
      ),
    );
  }
}
