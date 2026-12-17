enum SettingsRoute {
  shortcuts('quickActions', 'quick-actions'),
  exchangeShortcuts('exchangeQuickActions', 'exchange-quick-actions'),
  walletSettings('walletSettings', 'bitcoin-settings'),
  payjoinSettings('payjoinSettings', 'payjoin-settings'),
  payjoinAdvancedSettings(
    'payjoinAdvancedSettings',
    'payjoin-advanced-settings',
  ),
  appSettings('appSettings', 'app-settings'),
  about('about', 'about'),
  experimental('experimental', 'experimental-settings'),
  permissions('permissions', 'permissions');

  /// The registered GoRouter name, which can differ from the Dart enum name.
  final String routeName;
  final String path;

  const SettingsRoute(this.routeName, this.path);
}
