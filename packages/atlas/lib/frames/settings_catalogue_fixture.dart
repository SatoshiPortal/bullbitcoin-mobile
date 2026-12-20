import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// English mainnet settings on a non-iOS device, before Exchange sign-in and
/// with developer and superuser controls off. Platform actions stay simulated.
final class SettingsCatalogueEntry {
  final String id;
  final String title;
  final IconData icon;
  final String keywords;
  final List<String> sections;
  final bool home;
  final AtlasNavigationAction? navigation;

  const SettingsCatalogueEntry(
    this.id,
    this.title,
    this.icon,
    this.keywords, {
    this.sections = const [],
    this.home = false,
    this.navigation,
  });

  List<String> get path => ['Settings', ...sections, title];
  Iterable<String> get terms => [...path, ...keywords.split('|')];

  void open(BuildContext context, {bool accountReady = false}) {
    if (navigation case final action?) {
      AtlasLink.follow(context, action);
      return;
    }
    if (atlasEntryById(id)?.path != null) {
      AtlasLink.open(
        context,
        id,
        queryParameters: {
          if (accountReady && id == 'exchange-access') 'accountReady': 'true',
        },
      );
    } else {
      showAtlasNotice(context, '$title is not available in the atlas.');
    }
  }
}

const _general = ['App', 'General'];
const _security = ['App', 'Security'];
const _appearance = ['App', 'Appearance'];
const _wallet = ['Wallet'];
const _payments = ['Wallet', 'Payments'];
const _servers = ['Wallet', 'Servers'];
const _money = ['Backup', 'Money backup'];
const _dataBackup = ['Backup', 'Data backup'];
const _permissions = ['App', 'Security', 'Permissions'];

const arkSettingsEntry = SettingsCatalogueEntry(
  'ark-root',
  'Ark',
  Icons.account_balance_wallet_outlined,
  'ark wallet',
  sections: ['Danger Zone', 'Experimental'],
);

const metadataSettingsEntry = SettingsCatalogueEntry(
  'backup-data-backup',
  'Metadata',
  Icons.cloud_sync_outlined,
  'data backup|notes|history',
  sections: _dataBackup,
);

SettingsCatalogueEntry silentPaymentsSettingsEntry(BuildContext context) =>
    SettingsCatalogueEntry(
      AtlasFixtureVariants.of(context, 'settings-danger-zone') ==
              'silent-configured'
          ? 'tools-sp-wallet-detail'
          : 'tools-sp-setup',
      'Silent Payments',
      Icons.visibility_off_outlined,
      'new silent payments wallet|silent payments wallet settings',
      sections: const ['Danger Zone', 'Experimental'],
    );

bool settingsFixtureRegtest(BuildContext context) =>
    (GoRouterState.of(context).uri.queryParameters['walletNetwork'] ??
        Uri.base.queryParameters['walletNetwork']) ==
    'regtest';

String settingsExchangeVariant(BuildContext context) {
  final pathReady =
      GoRouterState.of(context).uri.queryParameters['accountReady'] == 'true';
  return AtlasFixtureVariants.of(
    context,
    'settings-hub',
    fallback: pathReady ? 'signed-in' : 'signed-out',
  );
}

bool settingsAccountReady(BuildContext context) =>
    settingsExchangeVariant(context) == 'signed-in';

const settingsCatalogue = [
  SettingsCatalogueEntry(
    'settings-app',
    'App',
    Icons.app_settings_alt,
    'app preferences|application settings|general settings|App Settings',
    home: true,
  ),
  SettingsCatalogueEntry(
    'backup-settings',
    'Backup',
    Icons.backup_outlined,
    'backup|recovery|recover wallet|seed backup',
    home: true,
  ),
  SettingsCatalogueEntry(
    'backup-options',
    'Recovery phrase',
    Icons.save_as,
    'create backup|save backup|back up wallet',
    sections: _money,
  ),
  SettingsCatalogueEntry(
    'backup-recoverbull',
    'Encrypted vault',
    Icons.cloud_circle,
    'encrypted backup|cloud backup|encrypted vault|vault recovery',
    sections: _money,
  ),
  SettingsCatalogueEntry(
    'tools-labels',
    'Labels',
    Icons.sell,
    'wallet labels|transaction labels|BIP329|import labels|export labels|notes|history',
    sections: _dataBackup,
  ),
  SettingsCatalogueEntry(
    'activity-export',
    'Transactions',
    Icons.file_download,
    'export transactions|transaction export|CSV|wallet history|notes|transaction history',
    sections: _dataBackup,
  ),
  SettingsCatalogueEntry(
    'settings-wallet',
    'Wallet',
    Icons.currency_bitcoin,
    'wallet|bitcoin|network settings|on-chain settings|bitcoin settings|Wallet Settings',
    home: true,
  ),
  SettingsCatalogueEntry(
    'exchange-access',
    'Exchange',
    Icons.currency_exchange,
    'account|exchange account|trading|buy and sell|Exchange Settings|Account Settings',
    home: true,
  ),
  SettingsCatalogueEntry(
    'terms-of-service',
    'Terms of service',
    Icons.description,
    'terms and conditions|legal|user agreement|TOS',
    sections: ['About'],
  ),
  SettingsCatalogueEntry(
    'settings-service-status',
    'Status',
    Icons.monitor_heart,
    'service health|system status|online|outage',
    home: true,
  ),
  SettingsCatalogueEntry(
    'settings-logs',
    'Logs',
    Icons.article,
    'debug logs|diagnostic logs|app logs|export logs',
    sections: ['Status'],
  ),
  SettingsCatalogueEntry(
    'settings-about',
    'About',
    Icons.info_outline,
    'GitHub|source code|terms',
    home: true,
  ),
  SettingsCatalogueEntry(
    'source-code',
    'Source code',
    Icons.code,
    'GitHub',
    sections: ['About'],
  ),
  SettingsCatalogueEntry(
    'import-home',
    'Add a wallet',
    Icons.sim_card_download,
    'add wallet|recover wallet|import mnemonic|watch-only wallet|hardware wallet',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'send-broadcast',
    'Broadcast a transaction',
    Icons.satellite_alt,
    'broadcast signed transaction|push transaction|raw transaction|transaction hex|PSBT',
    sections: _wallet,
    navigation: AtlasNavigationAction.openBroadcast,
  ),
  SettingsCatalogueEntry(
    'settings-payjoin',
    'Payjoin',
    Icons.compare_arrows,
    'payjoin privacy|collaborative transaction|P2EP',
    sections: _payments,
  ),
  SettingsCatalogueEntry(
    'move-swap-settings',
    'Swaps',
    Icons.swap_horiz,
    'swaps|boltz|fallback provider|swap provider|lightning|liquid|autoswap|automatic swap|auto transfer|instant wallet balance|swap restore|recover swap|rescue swap|refund|stuck swap',
    sections: _payments,
  ),
  SettingsCatalogueEntry(
    'settings-electrum',
    'Electrum servers',
    Icons.hub,
    'bitcoin node|electrum node|custom server|personal node',
    sections: _servers,
  ),
  SettingsCatalogueEntry(
    'settings-mempool',
    'Mempool server',
    Icons.memory,
    'block explorer|fee estimation|transaction fees|mempool API',
    sections: _servers,
  ),
  SettingsCatalogueEntry(
    'tools-fee-source',
    'Fee estimates',
    Icons.tune,
    'fee source|fee estimates source|Bitcoin fee source|Electrum|Mempool',
    sections: _payments,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Language',
    Icons.language,
    'locale|translation|display language|preferred language',
    sections: _general,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Currency',
    Icons.attach_money,
    'fiat currency|local currency|default currency|exchange currency',
    sections: _general,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Bitcoin unit',
    Icons.currency_bitcoin,
    'BTC|sats',
    sections: _general,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Amount input',
    Icons.calculate_outlined,
    'default amount input|enter amounts in',
    sections: _general,
  ),
  SettingsCatalogueEntry(
    'settings-shortcuts',
    'Shortcuts',
    Icons.tune,
    'quick actions',
    sections: _general,
  ),
  SettingsCatalogueEntry(
    'start-pin-settings',
    'Security PIN',
    Icons.fiber_pin,
    'PIN code|passcode|app lock|authentication|change PIN',
    sections: _security,
  ),
  SettingsCatalogueEntry(
    'settings-tor',
    'Tor',
    Icons.vpn_lock,
    'Tor proxy|Orbot|onion routing|embedded Tor|privacy network|socks5|anonymous',
    sections: _security,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Dark Mode',
    Icons.palette,
    'appearance|dark mode|light mode|system theme|Theme',
    sections: _appearance,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Screen Privacy',
    Icons.screenshot_monitor,
    'screenshots|screen recording|capture protection|privacy',
    sections: _security,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Payment animations',
    Icons.animation,
    'payment animation|animation|progress animation|transaction details|reduce motion',
    sections: _appearance,
  ),
  SettingsCatalogueEntry(
    'settings-permissions',
    'Send error reports',
    Icons.bug_report_outlined,
    'crash reports|bug reports|diagnostics|telemetry|error logs',
    sections: _permissions,
  ),
  SettingsCatalogueEntry(
    'settings-permissions',
    'Permissions',
    Icons.verified_user_outlined,
    'notifications|background tasks|battery|alerts',
    sections: _security,
  ),
];
