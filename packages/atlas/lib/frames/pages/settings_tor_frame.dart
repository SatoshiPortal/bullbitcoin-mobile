import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Card, Icon, Icons;

class SettingsTorFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsTorFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _TorFixture(),
  );
}

class _TorFixture extends StatefulWidget {
  const _TorFixture();

  @override
  State<_TorFixture> createState() => _TorFixtureState();
}

class _TorFixtureState extends State<_TorFixture> {
  bool useProxy = false;
  String mode = 'Automatic';

  void _previewOnly() => BullSnackBar.show(
    context,
    message: 'Tor connections are not opened in the atlas.',
  );

  @override
  Widget build(BuildContext context) => TorSettingsPage(
    title: 'Tor Settings',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
    panel: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: TorProxySection(
        proxyTitle: 'Local SOCKS5 proxy (advanced)',
        proxyDescription: 'You can use Orbot in VPN mode to route Bull’s network traffic through Tor. Configuring Orbot’s SOCKS port below only routes RecoverBull and Bitcoin Electrum .onion traffic through Tor.',
        learnLabel: 'Learn about Orbot',
        portTitle: 'Tor Proxy Port',
        port: 'Port: 9050',
        useProxy: useProxy,
        onProxyChanged: (value) => setState(() => useProxy = value),
        onLearn: _previewOnly,
        onPort: _previewOnly,
        externalStatus: useProxy
            ? const _StatusFixture(
                label: 'Local SOCKS5 proxy status',
                status: 'Proxy not checked',
                description:
                    'Bull has not checked the configured SOCKS5 proxy yet.',
              )
            : null,
        embeddedTitle: 'Embedded Tor',
        embeddedDescription: 'Bull’s built-in Tor routing protects RecoverBull and Bitcoin Electrum .onion servers. Other app traffic is not routed through Tor.',
        embeddedTransport: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Connection method',
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Gap(12),
                Semantics(
                  label: 'Connection method',
                  child: BullDropdown(
                    value: mode,
                    items: [
                      for (final name in ['Automatic', 'Direct', 'Snowflake'])
                        BullPickerItem(value: name, label: name),
                    ],
                    onChanged: (value) => setState(() => mode = value),
                  ),
                ),
                const Gap(8),
                Text(
                  switch (mode) {
                    'Direct' => 'Connects directly to the Tor network without a pluggable transport.',
                    'Snowflake' => 'Uses volunteer Snowflake proxies to reach Tor from a filtered network.',
                    _ => 'Tries a direct Tor connection first and uses Snowflake if the network appears to block Tor.',
                  },
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
        embeddedStatus: const _StatusFixture(
          label: 'Connection Status',
          status: 'Ready',
          description: 'Tor proxy is running and ready',
          routeLabel: 'Active transport: Direct',
          online: true,
        ),
      ),
    ),
  );
}

class _StatusFixture extends StatelessWidget {
  final String label;
  final String status;
  final String description;
  final String? routeLabel;
  final bool online;

  const _StatusFixture({
    required this.label,
    required this.status,
    required this.description,
    this.routeLabel,
    this.online = false,
  });

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          ),
          const Gap(16),
          Row(
            children: [
              SizedBox.square(
                dimension: 48,
                child: Icon(
                  online ? Icons.check_circle : Icons.help_outline,
                  color: online ? context.bull.success : context.bull.textMuted,
                ),
              ),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Gap(4),
                    Text(
                      description,
                      style: context.bullType.label.copyWith(
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    if (routeLabel case final route?) ...[
                      const Gap(4),
                      Text(
                        route,
                        style: context.bullType.label.copyWith(
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const Gap(12),
        ],
      ),
    ),
  );
}
