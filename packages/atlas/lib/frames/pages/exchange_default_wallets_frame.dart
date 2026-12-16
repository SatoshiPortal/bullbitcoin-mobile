import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show TextInputType;

class ExchangeDefaultWalletsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeDefaultWalletsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      return ExchangeDefaultWalletsPage(
        title: 'Default Bitcoin Wallets',
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'exchange-settings'),
        editor: switch (variant) {
          'loading' => const ExchangeWalletsLoading(),
          'failure' => ExchangeWalletsMessage(
            text: 'Failed to load default wallets',
            action: (label: 'Retry', onPressed: () {}),
          ),
          _ => ExchangeDefaultWalletsEditor(
            description: 'Set default wallet addresses for automatic Bitcoin withdrawals.',
            bitcoin: _field(context, 'Bitcoin Address'),
            lightning: _field(
              context,
              'Lightning (LN address)',
              lightning: true,
              saved: variant == 'saved',
              saving: variant == 'saving',
              unverified: variant == 'unverified',
            ),
            liquid: _field(context, 'Liquid address'),
          ),
        },
      );
    },
  );
}

ExchangeWalletField _field(
  BuildContext context,
  String label, {
  bool lightning = false,
  bool saved = false,
  bool saving = false,
  bool unverified = false,
}) {
  final address = saved || saving || unverified ? 'demo@example.invalid' : '';
  return ExchangeWalletField(
    label: label,
    saving: saving,
    delete: saved ? (label: 'Delete', onPressed: () {}) : null,
    cancel: saving ? (label: 'Cancel', onPressed: null) : null,
    save: saving ? (label: 'Save', onPressed: null) : null,
    error: unverified
        ? 'We could not tell whether this address was saved. Check it below before you save again.'
        : null,
    checkAgain: unverified ? (label: 'Check again', onPressed: () {}) : null,
    destination: BullPaymentDestinationInput(
      value: address,
      validAddress: address.isEmpty
          ? null
          : BullAddressLinkLabel(address, style: context.bullType.body),
      kind: address.isEmpty ? null : 'Lightning address',
      enabled: !saving,
      hint: 'Enter address',
      keyboardType: lightning ? TextInputType.emailAddress : TextInputType.text,
      pasteLabel: 'Paste',
      scanLabel: 'Scan',
      clearLabel: 'Clear',
      onChanged: (_) {},
      onCommitted: (_) {},
      onPaste: () {},
      onScan: () {},
      onClear: () {},
    ),
  );
}
