import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_state_fixture.dart';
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
    show SettingsLocalizations, confirmSettingsChangeInSheet;
import 'package:material_ui/material_ui.dart';

class SettingsAboutFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsAboutFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final copy = SettingsLocalizations.of(context);
      return SettingsListPage(
        title: copy.settingsAboutTitle,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        rows: [
          SettingsListGroup(
            rows: [
              for (final (title, icon, url) in [
                (
                  copy.settingsSourceCodeTitle,
                  Icons.code,
                  'https://github.com/SatoshiPortal/bullbitcoin-mobile',
                ),
                (
                  copy.settingsTermsOfServiceTitle,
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
      );
    },
  );
}

class SettingsDangerZoneFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsDangerZoneFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final copy = SettingsLocalizations.of(context);
      final state = SettingsStateFixture.read(context, entry.id);
      final experimental = state['experimental'] == 'on';
      final network = switch (state['network']) {
        'mainnet' => 'mainnet',
        'testnet' => 'testnet',
        'regtest' => 'regtest',
        _ => settingsFixtureRegtest(context) ? 'regtest' : 'mainnet',
      };
      final original = silentPaymentsSettingsEntry(context);
      final silent = SettingsCatalogueEntry(
        state['configuration'] == 'silent-configured'
            ? 'tools-sp-wallet-detail'
            : 'tools-sp-setup',
        copy.settingsSilentPaymentsTitle,
        original.icon,
        original.keywords,
      );
      void select(Map<String, String> changes) =>
          SettingsStateFixture.select(context, entry.id, state, changes);
      return SettingsListPage(
        title: copy.settingsDangerZoneTitle,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        rows: [
          SettingsListSection(
            title: copy.settingsExperimentalSection,
            warning: true,
            rows: [
              SettingsListRow(
                icon: Icons.science_outlined,
                title: copy.appSettingsDevModeTitle,
                trailing: SettingsNamedControl(
                  label: copy.appSettingsDevModeTitle,
                  child: SettingsSwitchControl(
                    value: experimental,
                    onChanged: (enabled) async {
                      if (!enabled &&
                          !await confirmSettingsChangeInSheet(
                            context,
                            title: copy.settingsExperimentalOffTitle,
                            message: copy.settingsExperimentalOffMessage,
                            confirmLabel: copy.settingsExperimentalTurnOff,
                            cancelLabel:
                                copy.walletDeletionConfirmationCancelButton,
                          )) {
                        return;
                      }
                      if (!context.mounted) return;
                      select({
                        'experimental': SettingsStateFixture.flag(enabled),
                        if (!enabled) 'network': 'mainnet',
                      });
                    },
                  ),
                ),
              ),
              if (experimental && network == 'regtest')
                SettingsExperimentalFeatureRow(
                  icon: arkSettingsEntry.icon,
                  title: arkSettingsEntry.title,
                  openLabel: copy.settingsOpenExperimentalFeature('Ark'),
                  enabled: state['ark'] == 'on',
                  onOpen: () => arkSettingsEntry.open(context),
                  onChanged: (enabled) =>
                      select({'ark': SettingsStateFixture.flag(enabled)}),
                ),
              if (experimental && network != 'regtest')
                SettingsExperimentalFeatureRow(
                  icon: silent.icon,
                  title: silent.title,
                  openLabel: copy.settingsOpenExperimentalFeature(
                    copy.settingsSilentPaymentsTitle,
                  ),
                  enabled: state['silent'] == 'on',
                  onOpen: () => silent.open(context),
                  onChanged: (enabled) async {
                    final silentConfigured =
                        silent.id == 'tools-sp-wallet-detail';
                    if (!enabled &&
                        silentConfigured &&
                        !await confirmSettingsChangeInSheet(
                          context,
                          title: copy.settingsSilentExperimentalOffTitle,
                          message: copy.settingsSilentExperimentalOffMessage,
                          confirmLabel: copy.settingsExperimentalTurnOff,
                          cancelLabel:
                              copy.walletDeletionConfirmationCancelButton,
                        )) {
                      return;
                    }
                    if (!context.mounted) return;
                    select({'silent': SettingsStateFixture.flag(enabled)});
                    if (enabled && !silentConfigured && context.mounted) {
                      silent.open(context);
                    }
                  },
                ),
              if (experimental)
                SettingsListRow(
                  icon: Icons.cloud_sync_outlined,
                  title: copy.settingsDataBackupTitle,
                  trailing: SettingsNamedControl(
                    label: copy.settingsDataBackupTitle,
                    child: SettingsSwitchControl(
                      value: state['backup'] == 'on',
                      onChanged: (value) =>
                          select({'backup': SettingsStateFixture.flag(value)}),
                    ),
                  ),
                ),
              if (network == 'testnet' || network == 'regtest')
                SettingsListRow(
                  icon: Icons.lock_outline,
                  title: network == 'regtest'
                      ? copy.exchangeRegtestBasicAuthTitle
                      : copy.exchangeTestnetBasicAuthTitle,
                  onTap: () => showAtlasNotice(
                    context,
                    'Credentials are not used in the atlas.',
                  ),
                ),
            ],
          ),
          SettingsListSection(
            title: copy.settingsDeveloperNetworkSection,
            rows: [
              SettingsListRow(
                icon: Icons.hub_outlined,
                title: copy.networkSelectorTitle,
                enabled: experimental,
                trailing: experimental
                    ? SettingsPickerControl<String>(
                        value: network,
                        items: [
                          (value: 'mainnet', label: copy.electrumMainnet),
                          (value: 'testnet', label: copy.electrumTestnet),
                          (value: 'regtest', label: copy.electrumRegtest),
                        ],
                        tooltip: copy.networkSelectorTitle,
                        onChanged: (value) => select({'network': value}),
                      )
                    : SettingsInlineLabel(switch (network) {
                        'regtest' => copy.electrumRegtest,
                        'testnet' => copy.electrumTestnet,
                        _ => copy.electrumMainnet,
                      }),
              ),
            ],
          ),
          SettingsListSection(
            title: copy.settingsSecretToolsSection,
            rows: [
              SettingsListRow(
                icon: Icons.vpn_key_outlined,
                title: copy.allSeedViewTitle,
                onTap: () => AtlasLink.open(context, 'backup-seed-viewer'),
              ),
              if (experimental)
                SettingsListRow(
                  icon: Icons.science,
                  title: copy.bitcoinSettingsBip85EntropiesTitle,
                  onTap: () => AtlasLink.open(context, 'tools-bip85'),
                ),
            ],
          ),
        ],
      );
    },
  );
}
