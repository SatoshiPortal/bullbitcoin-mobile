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

  const SettingsCatalogueEntry(
    this.id,
    this.title,
    this.icon,
    this.keywords, {
    this.sections = const [],
    this.home = false,
  });

  List<String> get path => ['Settings', ...sections, title];
  Iterable<String> get terms => [...path, ...keywords.split('|')];

  void open(BuildContext context) {
    if (atlasEntryById(id)?.path != null) {
      AtlasLink.open(context, id);
    } else {
      showAtlasNotice(context, '$title is not available in the atlas.');
    }
  }
}

const _app = ['App'];
const _wallet = ['Wallet'];
const _backup = ['Backup'];
const _permissions = ['App', 'Permissions'];

bool settingsAccountReady(BuildContext context) {
  final pathReady =
      GoRouterState.of(context).uri.queryParameters['accountReady'] == 'true';
  return AtlasFixtureVariants.of(
        context,
        'settings-hub',
        fallback: pathReady ? 'signed-in' : 'signed-out',
      ) ==
      'signed-in';
}

Iterable<SettingsCatalogueEntry> settingsCatalogueFor({
  required bool accountReady,
}) sync* {
  for (final item in _settingsCatalogue) {
    yield item;
    if (accountReady && item.id == 'exchange-access') {
      yield const SettingsCatalogueEntry(
        'exchange-settings',
        'Account Settings',
        Icons.account_circle_outlined,
        'Account Settings',
        home: true,
      );
    }
  }
}

const _settingsCatalogue = [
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
    'Start Backup',
    Icons.save_as,
    'create backup|save backup|back up wallet',
    sections: _backup,
  ),
  SettingsCatalogueEntry(
    'backup-recoverbull',
    'Recoverbull',
    Icons.cloud_circle,
    'encrypted backup|cloud backup|encrypted vault|vault recovery',
    sections: _backup,
  ),
  SettingsCatalogueEntry(
    'tools-labels',
    'Labels',
    Icons.sell,
    'wallet labels|transaction labels|BIP329|import labels|export labels',
    sections: _backup,
  ),
  SettingsCatalogueEntry(
    'activity-export',
    'Transaction History',
    Icons.file_download,
    'export transactions|transaction export|CSV|wallet history',
    sections: _backup,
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
    'Terms of Service',
    Icons.description,
    'terms and conditions|legal|user agreement|TOS',
    home: true,
  ),
  SettingsCatalogueEntry(
    'settings-service-status',
    'Service Status',
    Icons.monitor_heart,
    'service health|system status|online|outage',
    home: true,
  ),
  SettingsCatalogueEntry(
    'settings-logs',
    'Logs',
    Icons.article,
    'debug logs|diagnostic logs|app logs|export logs',
    home: true,
  ),
  SettingsCatalogueEntry(
    'source-code',
    'Source code',
    Icons.code,
    'GitHub',
    home: true,
  ),
  SettingsCatalogueEntry(
    'import-home',
    'Import Wallet',
    Icons.sim_card_download,
    'add wallet|recover wallet|import mnemonic|watch-only wallet|hardware wallet',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'send-broadcast',
    'Broadcast Transaction',
    Icons.satellite_alt,
    'broadcast signed transaction|push transaction|raw transaction|transaction hex|PSBT',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'settings-payjoin',
    'Payjoin',
    Icons.compare_arrows,
    'payjoin privacy|collaborative transaction|P2EP',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'move-autoswap',
    'Auto Swap',
    Icons.swap_vertical_circle,
    'autoswap|automatic swap|auto transfer|instant wallet balance',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'move-swap-settings',
    'Swaps',
    Icons.swap_horiz,
    'swaps|boltz|fallback provider|swap provider|lightning|liquid',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'move-swap-restore',
    'Swap Restore',
    Icons.restore,
    'swap restore|recover swap|rescue swap|refund|stuck swap|boltz',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'settings-electrum',
    'Electrum Server',
    Icons.hub,
    'bitcoin node|electrum node|custom server|personal node',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'settings-mempool',
    'Mempool Server',
    Icons.memory,
    'block explorer|fee estimation|transaction fees|mempool API',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'tools-fee-source',
    'Bitcoin fee source',
    Icons.tune,
    'Bitcoin fee source|Electrum|Mempool',
    sections: _wallet,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Language',
    Icons.language,
    'locale|translation|display language|preferred language',
    sections: _app,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Currency',
    Icons.attach_money,
    'fiat currency|local currency|default currency|exchange currency',
    sections: _app,
  ),
  SettingsCatalogueEntry(
    'settings-quick-actions',
    'Quick Actions',
    Icons.tune,
    'quick actions',
    sections: _app,
  ),
  SettingsCatalogueEntry(
    'start-pin-settings',
    'Security PIN',
    Icons.fiber_pin,
    'PIN code|passcode|app lock|authentication|change PIN',
    sections: _app,
  ),
  SettingsCatalogueEntry(
    'settings-tor',
    'Tor Settings',
    Icons.vpn_lock,
    'Tor proxy|Orbot|onion routing|embedded Tor|privacy network|socks5|anonymous',
    sections: _app,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Dark Mode',
    Icons.palette,
    'appearance|dark mode|light mode|system theme|Theme',
    sections: _app,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Screen Privacy',
    Icons.screenshot_monitor,
    'screenshots|screen recording|capture protection|privacy',
    sections: _app,
  ),
  SettingsCatalogueEntry(
    'settings-app',
    'Payment animations',
    Icons.animation,
    'payment animation|animation|progress animation|transaction details|reduce motion',
    sections: _app,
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
    sections: _app,
  ),
];
