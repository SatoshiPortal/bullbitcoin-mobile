import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class ExchangeDefaultWalletsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeDefaultWalletsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeDefaultWalletsView(
      title: 'Default Bitcoin Wallets',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-settings'),

      editor: const ExchangeDefaultWalletsEditorView(
        description:
            'Set default wallet addresses for automatic Bitcoin withdrawals.',
        bitcoin: _DemoWalletField(
          label: 'Bitcoin Address',
          value: 'Demo cold wallet',
        ),
        lightning: _DemoWalletField(
          label: 'Lightning (LN address)',
          value: 'Demo spending wallet',
        ),
        liquid: _DemoWalletField(
          label: 'Liquid address',
          value: 'Demo Liquid wallet',
        ),
      ),
    ),
  );
}

class _DemoWalletField extends StatelessWidget {
  final String label;
  final String value;

  const _DemoWalletField({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: BullText(
              label,
              style: context.bullType.body.copyWith(
                color: context.bull.onSurface,
              ),
            ),
          ),
          BullButton.secondary(
            label: 'Delete',
            onPressed: () {},
            size: BullButtonSize.small,
            compact: true,
          ),
        ],
      ),
      const SizedBox(height: 8),
      BullPaymentDestinationInput(
        value: value,
        hint: 'Enter address',
        pasteLabel: 'Paste',
        scanLabel: 'Scan',
        clearLabel: 'Clear',
        onChanged: (_) {},
        onPaste: () {},
        onScan: () {},
        onClear: () {},
        validAddress: BullText(value),
      ),
    ],
  );
}
