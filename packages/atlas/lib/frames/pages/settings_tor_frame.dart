import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart'
    show Builder, Icons, StateSetter, StatefulBuilder;

class SettingsTorFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsTorFrame({required this.entry, super.key});

  @override
  State<SettingsTorFrame> createState() => _SettingsTorFrameState();
}

final class _SettingsTorFrameState extends State<SettingsTorFrame> {
  bool _external = false;
  String _mode = 'Automatic';

  Future<void> _chooseProxy(
    BuildContext context,
    StateSetter setPageState,
  ) async {
    final selection = await BullBottomSheet.show<bool>(
      context: context,
      child: TorProxySheet(
        title: 'External proxy (Orbot)',
        embeddedLabel: 'Embedded Tor',
        externalLabel: 'Orbot',
        portTitle: 'SOCKS5 port',
        portSubtitle: '9050',
        onEditPort: () => BullSnackBar.show(
          context,
          message: 'Proxy port editing is not persisted in the atlas.',
        ),
        helpTitle: 'Help',
        learnAboutOrbotLabel: 'Learn about Orbot',
        onLearnAboutOrbot: () => BullSnackBar.show(
          context,
          message: 'External links are not opened in the atlas.',
        ),
        orbotVpnNote: 'Orbot’s VPN mode can route all app traffic through Tor.',
        saveLabel: 'Save',
        initialExternal: _external,
        onSave: (external) => Navigator.pop(context, external),
      ),
    );
    if (mounted && selection != null) setPageState(() => _external = selection);
  }

  Future<void> _chooseMode(
    BuildContext context,
    StateSetter setPageState,
  ) async {
    final selection = await BullBottomSheet.show<String>(
      context: context,
      child: Builder(
        builder: (sheetContext) => TorTransportSheet(
          title: 'Connection method',
          options: const ['Automatic', 'Direct', 'Snowflake'],
          selected: _mode,
          label: (value) =>
              value == 'Automatic' ? 'Automatic · recommended' : value,
          description: (value) => switch (value) {
            'Direct' => 'Connects directly to the Tor network without a pluggable transport.',
            'Snowflake' => 'Uses volunteer Snowflake proxies to reach Tor from a filtered network.',
            _ => 'Tries a direct Tor connection first and uses Snowflake if the network appears to block Tor.',
          },
          onSelected: (value) => Navigator.pop(sheetContext, value),
          onClose: () => Navigator.pop(sheetContext),
        ),
      ),
    );
    if (mounted && selection != null) setPageState(() => _mode = selection);
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => TorSettingsPage(
        title: 'Tor Settings',
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        panel: TorSettingsContent(
          connectionTitle: 'Connection',
          status: TorConnectionStatus(
            data: _external
                ? (
                    icon: Icons.info_outline,
                    tone: BullStatusTone.neutral,
                    title: 'Proxy not checked',
                    description: 'Orbot · Port: 9050',
                    showProgress: false,
                    progress: null,
                    action: (
                      label: 'Verify',
                      onPressed: () => BullSnackBar.show(
                        context,
                        message: 'Tor connections are not opened in the atlas.',
                      ),
                    ),
                  )
                : (
                    icon: Icons.check_circle_outline,
                    tone: BullStatusTone.success,
                    title: 'Tor is ready',
                    description: 'Active transport: Direct',
                    showProgress: false,
                    progress: null,
                    action: null,
                  ),
          ),
          settingsTitle: 'Settings',
          proxy: (
            title: 'External proxy (Orbot)',
            subtitle: _external
                ? 'Selected · Port: 9050'
                : 'Not selected · Port: 9050',
            onTap: () => _chooseProxy(context, setPageState),
          ),
          advanced: _external
              ? null
              : (
                  title: 'Advanced',
                  subtitle: 'Connection method · $_mode',
                  onTap: () => _chooseMode(context, setPageState),
                ),
          routingNote: 'Tor is used for RecoverBull and Bitcoin Electrum .onion servers. Other Bull traffic stays direct.',
        ),
      ),
    ),
  );
}
