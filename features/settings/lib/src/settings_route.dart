enum SettingsRoute {
  language('language'),
  experimental('experimental-settings'),
  shortcuts('quick-actions'),
  exchangeShortcuts('exchange-quick-actions'),
  walletSettings('bitcoin-settings'),
  payjoinSettings('payjoin-settings'),
  payjoinAdvancedSettings('payjoin-advanced-settings'),
  appSettings('app-settings'),
  about('about'),
  permissions('permissions');

  final String path;

  const SettingsRoute(this.path);
}

// Preserve existing named routes independently of the Dart enum identifiers.
const walletShortcutsRouteName = 'quickActions';
const exchangeShortcutsRouteName = 'exchangeQuickActions';
