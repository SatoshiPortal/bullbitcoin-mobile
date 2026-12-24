import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/settings_catalogue_fixture.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        SettingsExperimentalFeatureRow,
        SettingsInlineLabel,
        SettingsListGroup,
        SettingsListPage,
        SettingsListRow,
        SettingsListSection,
        SettingsNamedControl,
        SettingsPickerControl,
        SettingsSwitchControl;
import 'package:settings_pages/settings_pages.dart'
    show confirmSettingsChangeInSheet;
import 'package:material_ui/material_ui.dart';

class SettingsAboutFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsAboutFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SettingsListPage(
      title: 'About',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      rows: [
        SettingsListGroup(
          rows: [
            for (final (title, icon, url) in [
              (
                'Source code',
                Icons.code,
                'https://github.com/SatoshiPortal/bullbitcoin-mobile',
              ),
              (
                'Terms of service',
                Icons.description_outlined,
                'https://wallet.bullbitcoin.com/terms',
              ),
            ])
              SettingsListRow(
                icon: icon,
                title: title,
                external: true,
                onTap: () => showAtlasNotice(context, url),
              ),
          ],
        ),
      ],
    ),
  );
}

class SettingsDangerZoneFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsDangerZoneFrame({required this.entry, super.key});

  @override
  State<SettingsDangerZoneFrame> createState() =>
      _SettingsDangerZoneFrameState();
}

class _SettingsDangerZoneFrameState extends State<SettingsDangerZoneFrame> {
  bool experimental = true;
  bool dataBackup = false;
  bool arkEnabled = true;
  bool silentEnabled = true;
  String? selectedNetwork;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        final network =
            selectedNetwork ??
            (settingsFixtureRegtest(context) ? 'Regtest' : 'Mainnet');
        final silent = silentPaymentsSettingsEntry(context);
        return SettingsListPage(
          title: 'Danger Zone',
          onBack: () =>
              AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
          rows: [
            SettingsListSection(
              title: 'Experimental',
              warning: true,
              rows: [
                SettingsListRow(
                  icon: Icons.science_outlined,
                  title: 'Experimental features',
                  trailing: SettingsNamedControl(
                    label: 'Experimental features',
                    child: SettingsSwitchControl(
                      value: experimental,
                      onChanged: (enabled) async {
                        if (!enabled &&
                            !await confirmSettingsChangeInSheet(
                              context,
                              title: 'Turn off experimental features?',
                              message: 'The app returns to Mainnet. Silent Payments will be revoked. Your other choices are kept.',
                              confirmLabel: 'Turn off',
                              cancelLabel: 'Cancel',
                            )) {
                          return;
                        }
                        if (mounted) {
                          setPageState(() {
                            experimental = enabled;
                            if (!enabled) selectedNetwork = 'Mainnet';
                          });
                        }
                      },
                    ),
                  ),
                ),
                if (experimental && network == 'Regtest')
                  SettingsExperimentalFeatureRow(
                    icon: arkSettingsEntry.icon,
                    title: arkSettingsEntry.title,
                    openLabel: 'Open Ark',
                    enabled: arkEnabled,
                    onOpen: () => arkSettingsEntry.open(context),
                    onChanged: (enabled) =>
                        setPageState(() => arkEnabled = enabled),
                  ),
                if (experimental && network != 'Regtest')
                  SettingsExperimentalFeatureRow(
                    icon: silent.icon,
                    title: silent.title,
                    openLabel: 'Open Silent Payments',
                    enabled: silentEnabled,
                    onOpen: () => silent.open(context),
                    onChanged: (enabled) async {
                      final silentConfigured =
                          silent.id == 'tools-sp-wallet-detail';
                      if (!enabled &&
                          silentConfigured &&
                          !await confirmSettingsChangeInSheet(
                            context,
                            title: 'Turn off Silent Payments?',
                            message: 'Your Silent Payments wallet will be revoked and scanning will stop.',
                            confirmLabel: 'Turn off',
                            cancelLabel: 'Cancel',
                          )) {
                        return;
                      }
                      if (!mounted) return;
                      setPageState(() => silentEnabled = enabled);
                      if (enabled && !silentConfigured && context.mounted) {
                        silent.open(context);
                      }
                    },
                  ),
                if (experimental)
                  SettingsListRow(
                    icon: Icons.cloud_sync_outlined,
                    title: 'Data backup',
                    trailing: SettingsNamedControl(
                      label: 'Data backup',
                      child: SettingsSwitchControl(
                        value: dataBackup,
                        onChanged: (value) =>
                            setPageState(() => dataBackup = value),
                      ),
                    ),
                  ),
                if (network == 'Testnet')
                  SettingsListRow(
                    icon: Icons.lock_outline,
                    title: 'Exchange testnet credentials',
                    onTap: () => showAtlasNotice(
                      context,
                      'Credentials are not used in the atlas.',
                    ),
                  ),
              ],
            ),
            SettingsListSection(
              title: 'Developer network',
              rows: [
                SettingsListRow(
                  icon: Icons.hub_outlined,
                  title: 'Network',
                  enabled: experimental,
                  trailing: experimental
                      ? SettingsPickerControl<String>(
                          value: network,
                          items: const [
                            (value: 'Mainnet', label: 'Mainnet'),
                            (value: 'Testnet', label: 'Testnet'),
                            (value: 'Regtest', label: 'Regtest'),
                          ],
                          tooltip: 'Network',
                          onChanged: (value) =>
                              setPageState(() => selectedNetwork = value),
                        )
                      : SettingsInlineLabel(network),
                ),
              ],
            ),
            SettingsListSection(
              title: 'Secret tools',
              rows: [
                SettingsListRow(
                  icon: Icons.vpn_key_outlined,
                  title: 'Seed Viewer',
                  onTap: () => AtlasLink.open(context, 'backup-seed-viewer'),
                ),
                if (experimental)
                  SettingsListRow(
                    icon: Icons.science,
                    title: 'BIP85',
                    onTap: () => AtlasLink.open(context, 'tools-bip85'),
                  ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
