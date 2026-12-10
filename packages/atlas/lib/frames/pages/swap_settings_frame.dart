import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class SwapSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _SwapSettingsFixture(),
  );
}

class _SwapSettingsFixture extends StatefulWidget {
  const _SwapSettingsFixture();

  @override
  State<_SwapSettingsFixture> createState() => _SwapSettingsFixtureState();
}

class _SwapSettingsFixtureState extends State<_SwapSettingsFixture> {
  bool _fallback = false;
  bool _tested = false;

  @override
  Widget build(BuildContext context) => SwapSettingsPage(
    title: 'Swaps',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    fallbackLabel: 'Fallback swap provider',
    fallbackDescription: 'Swaps go through Boltz. When Boltz cannot be reached or does not accept the amount, a trusted provider handles the swap instead and holds the funds until it completes.',
    fallbackEnabled: _fallback,
    onFallbackChanged: (value) => setState(() => _fallback = value),
    server: (
      title: 'Swap server',
      host: 'Default',
      onEdit: null,
      test: Column(
        crossAxisAlignment: .stretch,
        children: [
          BullButton.secondary(
            label: 'Test connection',
            onPressed: () => setState(() => _tested = true),
          ),
          if (_tested) const BullText('Connected (demo)', role: .label),
        ],
      ),
    ),
    entries: [
      const Gap(24),
      BullSettingsEntryTile(
        label: 'Auto Swap Settings',
        onPressed: () => AtlasLink.open(context, 'move-autoswap'),
      ),
      BullSettingsEntryTile(
        label: 'Swap Restore',
        onPressed: () => AtlasLink.open(context, 'move-swap-restore'),
      ),
    ],
  );
}
