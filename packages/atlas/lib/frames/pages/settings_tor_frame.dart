import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart'
    show Builder, Icons, StateSetter, StatefulBuilder;

class SettingsTorFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsTorFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => TorSettingsPage(
      title: 'Tor Settings',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      panel: const AtlasTorPanel(),
    ),
  );
}

class AtlasTorPanel extends StatefulWidget {
  const AtlasTorPanel({super.key});

  @override
  State<AtlasTorPanel> createState() => _AtlasTorPanelState();
}

final class _AtlasTorPanelState extends State<AtlasTorPanel> {
  bool _external = false;
  String _mode = 'Automatic';
  int _port = 9050;
  String _activeTransport = 'Direct';

  Future<void> _chooseProxy(
    BuildContext context,
    StateSetter setPageState,
  ) async {
    var draftPort = _port;
    final selection = await showTorSettingsSheet<(bool, int)>(
      context,
      StatefulBuilder(
        builder: (context, setSheetState) => TorProxySheet(
          title: 'External proxy (Orbot)',
          embeddedLabel: 'Embedded Tor',
          externalLabel: 'Orbot',
          portTitle: 'SOCKS5 port',
          portSubtitle: '$draftPort',
          onEditPort: () async {
            final port = await showTorSettingsSheet<int>(
              context,
              Builder(
                builder: (context) => TorPortInputSheet(
                  currentPort: draftPort,
                  copy: const (
                    title: 'SOCKS5 port',
                    number: 'Port Number',
                    hint: '9050',
                    helper: 'Common local SOCKS5 port: 9050',
                    empty: 'Please enter a port number',
                    invalid: 'Please enter a valid number',
                    range: 'Port must be between 1 and 65535',
                    done: 'Done',
                    save: 'Save',
                  ),
                  onSave: (port) => Navigator.pop(context, port),
                ),
              ),
            );
            if (context.mounted && port != null) {
              setSheetState(() => draftPort = port);
            }
          },
          helpTitle: 'Help',
          learnAboutOrbotLabel: 'Learn about Orbot',
          onLearnAboutOrbot: () => showAtlasNotice(
            context,
            'External links are not opened in the atlas.',
          ),
          orbotVpnNote:
              'Orbot’s VPN mode can route all app traffic through Tor.',
          saveLabel: 'Save',
          initialExternal: _external,
          onSave: (external) => Navigator.pop(context, (external, draftPort)),
        ),
      ),
    );
    if (mounted && selection != null) {
      final (external, port) = selection;
      setPageState(() {
        _external = external;
        _port = port;
      });
    }
  }

  Future<void> _chooseMode(
    BuildContext context,
    StateSetter setPageState,
  ) async {
    final selection = await showTorSettingsSheet<String>(
      context,
      Builder(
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
    if (mounted && selection != null) {
      setPageState(() {
        _mode = selection;
        // The fixture models successful bootstrap (Automatic succeeds on Direct).
        _activeTransport = selection == 'Snowflake' ? 'Snowflake' : 'Direct';
      });
    }
  }

  @override
  Widget build(BuildContext context) => TorSettingsContent(
    connectionTitle: 'Connection',
    status: TorConnectionStatus(
      data: _external
          ? (
              icon: Icons.info_outline,
              tone: BullStatusTone.neutral,
              title: 'Proxy not checked',
              description: 'Orbot · Port: $_port',
              showProgress: false,
              action: (
                label: 'Verify',
                onPressed: () => showAtlasNotice(
                  context,
                  'Tor connections are not opened in the atlas.',
                ),
              ),
            )
          : (
              icon: Icons.check_circle_outline,
              tone: BullStatusTone.success,
              title: 'Tor is ready',
              description: 'Active transport: $_activeTransport',
              showProgress: false,
              action: null,
            ),
    ),
    settingsTitle: 'Settings',
    proxy: (
      title: 'External proxy (Orbot)',
      subtitle: _external
          ? 'Selected · Port: $_port'
          : 'Not selected · Port: $_port',
      onTap: () => _chooseProxy(context, setState),
    ),
    advanced: _external
        ? null
        : (
            title: 'Advanced',
            subtitle: 'Connection method · $_mode',
            onTap: () => _chooseMode(context, setState),
          ),
    routingNote: 'Tor is used for RecoverBull and Bitcoin Electrum .onion servers. Other Bull traffic stays direct.',
  );
}

/// The Tor sheet the server sheets open, with the same panel as the Tor page.
Future<void> showAtlasTorSettingsSheet(BuildContext context) =>
    showTorSettingsSheet<void>(
      context,
      const TorSettingsSheet(title: 'Tor Settings', panel: AtlasTorPanel()),
    );
