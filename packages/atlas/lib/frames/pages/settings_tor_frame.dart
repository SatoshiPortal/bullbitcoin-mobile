import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show Icons, StatefulBuilder;

class SettingsTorFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsTorFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _TorFixture(),
  );
}

final class _TorFixture extends StatefulWidget {
  const _TorFixture();

  @override
  State<_TorFixture> createState() => _TorFixtureState();
}

final class _TorFixtureState extends State<_TorFixture> {
  bool _external = false;
  String _mode = 'Automatic';

  Future<void> _chooseProxy() async {
    var draft = _external;
    final selection = await BullBottomSheet.show<bool>(
      context: context,
      child: StatefulBuilder(
        builder: (context, setDraft) => BullSheetContent(
          title: 'External proxy (Orbot)',
          body: Column(
            children: [
              for (final source in [false, true])
                BullPickerRow(
                  label: source ? 'Orbot' : 'Embedded Tor',
                  selected: source == draft,
                  onPressed: () => setDraft(() => draft = source),
                ),
              const BullListRow(title: 'SOCKS5 port', subtitle: '9050'),
            ],
          ),
          footer: BullButton.primary(
            label: 'Save',
            uppercase: true,
            onPressed: () => Navigator.pop(context, draft),
          ),
        ),
      ),
    );
    if (mounted && selection != null) setState(() => _external = selection);
  }

  Future<void> _chooseMode() async {
    final selection = await BullBottomSheet.show<String>(
      context: context,
      child: BullPickerSheet(
        title: 'Connection method',
        options: const ['Automatic', 'Direct', 'Snowflake'],
        isSelected: (value) => value == _mode,
        label: (value) =>
            value == 'Automatic' ? 'Automatic · recommended' : value,
        subtitle: (value) => switch (value) {
          'Direct' => 'Connects directly to Tor.',
          'Snowflake' => 'Uses volunteer Snowflake proxies to reach Tor.',
          _ => 'Tries Direct first and falls back to Snowflake if necessary.',
        },
      ),
    );
    if (mounted && selection != null) setState(() => _mode = selection);
  }

  @override
  Widget build(BuildContext context) => TorSettingsPage(
    title: 'Tor Settings',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
    panel: TorSettingsContent(
      connectionTitle: 'Connection',
      status: _external
          ? BullStatusBlock(
              icon: Icons.info_outline,
              tone: BullStatusTone.neutral,
              title: 'Proxy not checked',
              description: 'Orbot · Port: 9050',
              action: BullButton.secondary(
                label: 'Verify',
                uppercase: true,
                onPressed: () => BullSnackBar.show(
                  context,
                  message: 'Tor connections are not opened in the atlas.',
                ),
              ),
            )
          : const BullStatusBlock(
              icon: Icons.check_circle_outline,
              tone: BullStatusTone.success,
              title: 'Tor is ready',
              description: 'Active transport: Direct',
            ),
      settingsTitle: 'Settings',
      proxy: BullListRow(
        title: 'External proxy (Orbot)',
        subtitle: _external
            ? 'Selected · Port: 9050'
            : 'Not selected · Port: 9050',
        onTap: _chooseProxy,
      ),
      advanced: _external
          ? null
          : BullListRow(
              title: 'Advanced',
              subtitle: 'Connection method · $_mode',
              onTap: _chooseMode,
            ),
      routingNote: 'Tor is used for RecoverBull and Bitcoin Electrum .onion servers. Other app traffic is not routed through Tor.',
    ),
  );
}
