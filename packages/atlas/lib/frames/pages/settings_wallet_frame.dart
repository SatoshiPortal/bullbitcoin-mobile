import 'package:settings_pages/settings_pages.dart' show SettingsLocalizations;
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BuildContext,
        SettingsListGroup,
        SettingsListPage,
        SettingsListRow,
        SettingsListSection,
        StatelessWidget,
        Widget;
import 'package:material_ui/material_ui.dart' show IconData, Icons;
import 'package:primitives/primitives.dart';

class SettingsWalletFrame extends StatelessWidget {
  final AtlasEntry entry;
  final BitcoinNetwork network;

  const SettingsWalletFrame({
    required this.entry,
    this.network = BitcoinNetwork.mainnet,
    super.key,
  });

  static BitcoinNetwork networkFromUri(Uri uri) =>
      uri.queryParameters['walletNetwork'] == 'regtest'
      ? BitcoinNetwork.regtest
      : BitcoinNetwork.mainnet;

  bool _supports(NetworkCapability capability) =>
      NetworkCapabilities.supports(network, capability);

  SettingsListRow _row(
    BuildContext context,
    (String, IconData, String) data, {
    String? status,
  }) {
    final (label, icon, id) = data;
    return SettingsListRow(
      icon: icon,
      title: label,
      status: status,
      onTap: () => AtlasLink.open(
        context,
        id,
        queryParameters:
            id == 'move-swap-settings' && network == BitcoinNetwork.regtest
            ? const {'walletNetwork': 'regtest'}
            : const {},
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final copy = SettingsLocalizations.of(context);
      return SettingsListPage(
        title: copy.settingsWalletTitle,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        rows: [
          SettingsListGroup(
            rows: [
              _row(context, (
                copy.walletSettingsImportWalletTitle,
                Icons.add_card,
                'import-home',
              )),
              SettingsListRow(
                icon: Icons.satellite_alt,
                title: copy.bitcoinSettingsBroadcastTransactionTitle,
                onTap: () => AtlasLink.follow(
                  context,
                  AtlasNavigationAction.openBroadcast,
                ),
              ),
            ],
          ),
          SettingsListSection(
            title: copy.settingsPaymentsSection,
            rows: [
              if (_supports(NetworkCapability.publicFeeEstimates))
                _row(context, (
                  copy.settingsWalletFeeEstimatesTitle,
                  Icons.tune,
                  'tools-fee-source',
                ), status: AtlasWalletScope.of(context).feeSourceLabel),
              _row(context, (
                copy.settingsPayjoinTitle,
                Icons.compare_arrows,
                'settings-payjoin',
              )),
              _row(context, (
                copy.swapSettingsTitle,
                Icons.swap_horiz,
                'move-swap-settings',
              )),
            ],
          ),
          SettingsListSection(
            title: copy.settingsServersSection,
            rows: [
              _row(context, (
                copy.bitcoinSettingsElectrumServerTitle,
                Icons.hub_outlined,
                'settings-electrum',
              )),
              if (_supports(NetworkCapability.publicFeeEstimates))
                _row(context, (
                  copy.bitcoinSettingsMempoolServerTitle,
                  Icons.memory,
                  'settings-mempool',
                )),
            ],
          ),
        ],
      );
    },
  );
}
