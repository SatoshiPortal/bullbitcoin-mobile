import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/settings_catalogue_fixture.dart';
import 'package:bull_ui/pages.dart';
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
            for (final (title, subtitle, icon, url) in [
              (
                'Source code',
                'GitHub',
                Icons.code,
                'https://github.com/SatoshiPortal/bullbitcoin-mobile',
              ),
              (
                'Terms of service',
                'Bull Bitcoin',
                Icons.description_outlined,
                'https://wallet.bullbitcoin.com/terms',
              ),
            ])
              SettingsListRow(
                icon: icon,
                title: title,
                subtitle: subtitle,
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
  String? selectedNetwork;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        final network =
            selectedNetwork ??
            (settingsFixtureRegtest(context) ? 'Regtest' : 'Mainnet');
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
                  subtitle: 'Unlocks experimental features and network tools.',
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
                if (network == 'Regtest')
                  SettingsListRow(
                    icon: arkSettingsEntry.icon,
                    title: arkSettingsEntry.title,
                    onTap: () => arkSettingsEntry.open(context),
                  ),
                if (experimental && network != 'Regtest')
                  SettingsListRow(
                    icon: Icons.visibility_off_outlined,
                    title: 'Silent Payments',
                    subtitle: 'Create Silent Payments Wallet',
                    onTap: () => AtlasLink.open(context, 'tools-sp-setup'),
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
                  subtitle: 'Requires PIN',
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
