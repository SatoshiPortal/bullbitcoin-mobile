import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:settings/src/settings_hub_bindings.dart';
import 'package:settings/testing.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'search_registry.dart';

const searchSettings = searchRegistry;

void main() {
  group('settings search', () {
    test('matches an English localized title', () {
      final items = _englishItems();

      final results = searchSettings(items, 'mempool server');

      expect(results.first.id, SettingsItemId.mempool);
    });

    test('finds the localized fee source on supported Bitcoin networks', () {
      for (final environment in [NetworkEnv.mainnet, NetworkEnv.testnet]) {
        final items = buildSettingsItems(
          environment: environment,
          localization: SettingsLocalizationsFr(),
        );
        for (final alias in [
          'source des estimations de frais',
          'source des frais',
          'Source des frais Bitcoin',
          'fee source',
        ]) {
          final result = searchSettings(items, alias).first;
          expect(result.id, SettingsItemId.feeSource, reason: alias);
          expect(result.section, SettingsItemSection.payments);
        }
      }

      final regtest = buildSettingsItems(
        environment: NetworkEnv.regtest,
        localization: SettingsLocalizationsFr(),
      );
      expect(
        regtest.any((item) => item.id == SettingsItemId.feeSource),
        isFalse,
      );
    });

    test(
      'finds the local and English fee source aliases in every locale',
      () async {
        for (final locale in SettingsLocalizations.supportedLocales) {
          final localization = await SettingsLocalizations.delegate.load(
            locale,
          );
          final items = buildSettingsItems(
            environment: NetworkEnv.mainnet,
            localization: localization,
          );
          for (final alias in [
            ...localization.settingsSearchFeeSourceKeywords.split('|'),
            'fee source',
          ]) {
            expect(
              searchSettings(items, alias).map((result) => result.id),
              contains(SettingsItemId.feeSource),
              reason: '$locale: $alias',
            );
          }
        }
      },
    );

    test('matches a dedicated English keyword', () {
      final results = searchSettings(_englishItems(), 'block explorer');

      expect(results, hasLength(1));
      expect(results.single.id, SettingsItemId.mempool);
    });

    test('matches a dedicated Assamese keyword', () {
      final localization = SettingsLocalizationsAs();
      final items = buildSettingsItems(
        environment: NetworkEnv.mainnet,
        localization: localization,
      );

      final results = searchSettings(items, 'ব্লক এক্সপ্লোৰাৰ');

      expect(results, hasLength(1));
      expect(results.single.id, SettingsItemId.mempool);
    });

    test('matches dedicated metadata for another localized setting', () {
      final localization = SettingsLocalizationsAs();
      final items = buildSettingsItems(
        environment: NetworkEnv.mainnet,
        localization: localization,
      );

      final results = searchSettings(items, 'আন্ধাৰ');

      expect(results.first.id, SettingsItemId.theme);
    });

    test('keeps English terms as a fallback in another locale', () {
      final localization = SettingsLocalizationsAs();
      final items = buildSettingsItems(
        environment: NetworkEnv.mainnet,
        localization: localization,
      );

      final results = searchSettings(items, 'transaction fees');

      expect(results, hasLength(1));
      expect(results.single.id, SettingsItemId.mempool);
    });

    test('does not index user-facing descriptions', () {
      expect(searchSettings(_englishItems(), 'different networks'), isEmpty);
    });

    test('ranks a title match above section matches', () {
      final results = searchSettings(_englishItems(), 'bitcoin settings');

      expect(results.first.id, SettingsItemId.walletSettings);
    });

    test('includes nested backup and superuser settings', () {
      final items = _englishItems(
        isSuperuser: true,
        isDevModeEnabled: true,
        environment: NetworkEnv.testnet,
      );
      final expectedIds = {
        'dev mode': SettingsItemId.devMode,
        'testnet user credentials': SettingsItemId.testnetCredentials,
        'recoverbull': SettingsItemId.encryptedVault,
        'transaction history': SettingsItemId.transactionHistory,
        'seed viewer': SettingsItemId.seedViewer,
      };

      for (final MapEntry(key: query, value: id) in expectedIds.entries) {
        final results = searchSettings(items, query);
        expect(results, isNotEmpty, reason: query);
        expect(results.first.id, id, reason: query);
      }
    });

    test('places wallet import under the Wallet section', () {
      final items = _englishItems();

      expect(items.byId(SettingsItemId.backup).title, 'Backup');
      expect(
        items.byId(SettingsItemId.importWallet).section,
        SettingsItemSection.wallet,
      );
      expect(items.byId(SettingsItemId.importWallet).path, [
        'Settings',
        'Wallet',
        'Add a wallet',
      ]);
    });

    test('orders and labels root settings for progressive disclosure', () {
      final items = _englishItems();
      final rootItems = items.inSection(SettingsItemSection.root);

      expect(rootItems.map((item) => item.id), [
        SettingsItemId.appSettings,
        SettingsItemId.backup,
        SettingsItemId.walletSettings,
        SettingsItemId.exchange,
        SettingsItemId.servicesStatus,
        SettingsItemId.about,
      ]);
      expect(rootItems.map((item) => item.title), [
        'App',
        'Backup',
        'Wallet',
        'Exchange',
        'Status',
        'About',
      ]);
      expect(items.byId(SettingsItemId.swaps).title, 'Swaps');
      expect(items.byId(SettingsItemId.swaps).path, [
        'Settings',
        'Wallet',
        'Payments',
        'Swaps',
      ]);
      final fees = searchSettings(items, 'fee source').first;
      expect(fees.path, ['Settings', 'Wallet', 'Payments', 'Fee estimates']);
      expect(items.byId(SettingsItemId.swaps).subtitle, isNull);
      expect(items.byId(SettingsItemId.electrum).title, 'Electrum servers');
      expect(items.byId(SettingsItemId.mempool).title, 'Mempool server');
    });

    test('lists shortcuts and the dark mode switch in App Settings', () {
      final items = _englishItems();

      expect(
        items.byId(SettingsItemId.shortcuts).section,
        SettingsItemSection.general,
      );
      expect(items.byId(SettingsItemId.shortcuts).title, 'Shortcuts');
      final theme = items.byId(SettingsItemId.theme);
      expect(theme.title, 'Dark Mode');
      expect(theme.isInlineControl, isTrue);
    });

    test(
      'Exchange is one hub entry; Preferences is a signed-in search result',
      () {
        const signedIn = ExchangeAccessSignedIn(
          ExchangeSession(
            environment: ExchangeEnvironment.mainnet,
            epoch: 1,
            sessionId: 'test',
          ),
        );
        final hub = _englishItems().inSection(SettingsItemSection.root);
        expect(
          hub.where((item) => item.title.toLowerCase().contains('exchange')),
          hasLength(1),
        );
        final ready = SettingsHubBindings.exchangeSectionEntries(
          SettingsLocalizationsEn(),
          access: signedIn,
          exchangeVisible: true,
          websiteOnly: false,
        );
        final preferences = ready.singleWhere(
          (entry) => entry.title == 'Preferences',
        );
        expect(preferences.showOnHome, isFalse);
        expect(preferences.breadcrumbs, [
          'Settings',
          'Exchange',
          'Account settings',
          'Preferences',
        ]);
        for (final (access, visible, websiteOnly) in [
          (
            const ExchangeAccessSignedOut(ExchangeEnvironment.mainnet),
            true,
            false,
          ),
          (
            const ExchangeAccessCredentialUnreadable(
              ExchangeEnvironment.mainnet,
            ),
            true,
            false,
          ),
          (signedIn, true, true),
          (signedIn, false, false),
        ]) {
          expect(
            SettingsHubBindings.exchangeSectionEntries(
              SettingsLocalizationsEn(),
              access: access,
              exchangeVisible: visible,
              websiteOnly: websiteOnly,
            ),
            isEmpty,
          );
        }
      },
    );
    test('finds Shortcuts under its former names in every locale', () async {
      expect(SettingsLocalizations.supportedLocales, hasLength(27));
      for (final locale in SettingsLocalizations.supportedLocales) {
        final localization = await SettingsLocalizations.delegate.load(locale);
        final items = buildSettingsItems(
          environment: NetworkEnv.mainnet,
          localization: localization,
        );
        final item = items.byId(SettingsItemId.shortcuts);
        final legacyTerms = localization.settingsSearchShortcutsKeywords.split(
          '|',
        );
        for (final query in [item.title, 'quick actions', ...legacyTerms]) {
          expect(
            searchSettings(items, query).map((result) => result.id),
            contains(SettingsItemId.shortcuts),
            reason: '$locale: $query',
          );
        }
      }
    });

    test('groups developer controls in Danger Zone', () {
      final items = _englishItems(isSuperuser: true, isDevModeEnabled: true);

      expect(
        items
            .inSection(SettingsItemSection.experimental)
            .map((item) => item.id),
        [
          SettingsItemId.sp,
          SettingsItemId.devMode,
          SettingsItemId.dataBackupFlag,
        ],
      );
      expect(
        items.byId(SettingsItemId.testnetMode).section,
        SettingsItemSection.developerNetwork,
      );
      expect(searchSettings(items, 'new silent payments wallet').first.path, [
        'Settings',
        'Danger Zone',
        'Experimental',
        'Silent Payments',
      ]);
    });

    test('supports dedicated semantic aliases across the registry', () {
      final items = _englishItems(
        isSuperuser: true,
        isDevModeEnabled: true,
        environment: NetworkEnv.testnet,
      );
      final expectedIds = {
        'trading': SettingsItemId.exchange,
        'seed backup': SettingsItemId.backup,
        'create backup': SettingsItemId.recoveryPhrase,
        'cloud backup': SettingsItemId.encryptedVault,
        'transaction labels': SettingsItemId.labels,
        'CSV': SettingsItemId.transactionHistory,
        'network settings': SettingsItemId.walletSettings,
        'general settings': SettingsItemId.appSettings,
        'user agreement': SettingsItemId.termsOfService,
        'service health': SettingsItemId.servicesStatus,
        'watch-only wallet': SettingsItemId.importWallet,
        'transaction hex': SettingsItemId.broadcastTransaction,
        'collaborative transaction': SettingsItemId.payjoin,
        'automatic swap': SettingsItemId.swaps,
        'swap provider': SettingsItemId.swaps,
        'swap server': SettingsItemId.swaps,
        'recover a swap': SettingsItemId.swaps,
        'personal node': SettingsItemId.electrum,
        'block explorer': SettingsItemId.mempool,
        'testing mode': SettingsItemId.testnetMode,
        'recovery phrase': SettingsItemId.recoveryPhrase,
        'child seeds': SettingsItemId.bip85,
        'display language': SettingsItemId.language,
        'theme': SettingsItemId.theme,
        'local currency': SettingsItemId.currency,
        'passcode': SettingsItemId.securityPin,
        'diagnostic logs': SettingsItemId.logs,
        'orbot': SettingsItemId.tor,
        'screen recording': SettingsItemId.screenPrivacy,
        'developer mode': SettingsItemId.devMode,
        'basic auth': SettingsItemId.testnetCredentials,
        'crash reports': SettingsItemId.errorReporting,
      };

      for (final MapEntry(key: query, value: id) in expectedIds.entries) {
        expect(
          searchSettings(items, query).first.id,
          id,
          reason: 'Expected "$query" to find ${id.name}',
        );
      }
    });

    test('describes where a nested result is found', () {
      final result = searchSettings(
        _englishItems(),
        'transaction history',
      ).first;

      expect(result.path, [
        'Settings',
        'Backup',
        'Data backup',
        'Transactions',
      ]);
    });

    test('omits inaccessible superuser settings', () {
      final items = _englishItems();

      expect(searchSettings(items, 'dev mode'), isEmpty);
      expect(searchSettings(items, 'seed viewer'), isEmpty);
      expect(searchSettings(items, 'testnet user credentials'), isEmpty);
    });

    test('finds the Data backup destination only when it is available', () {
      for (final available in [false, true]) {
        final items = buildSettingsItems(
          localization: SettingsLocalizationsEn(),
          environment: NetworkEnv.mainnet,
          isSuperuser: true,
          isDevModeEnabled: true,
          hasDataBackupFlag: true,
          dataBackupAvailable: available,
        );
        final results = searchSettings(
          items,
          'metadata',
        ).map((item) => item.id);
        expect(
          results,
          unorderedEquals([
            SettingsItemId.dataBackupFlag,
            if (available) SettingsItemId.dataBackup,
          ]),
        );
        for (final alias in ['data backup', 'notes', 'history']) {
          expect(
            searchSettings(
              items,
              alias,
            ).any((item) => item.id == SettingsItemId.dataBackup),
            available,
            reason: alias,
          );
        }
        if (available) {
          expect(items.byId(SettingsItemId.dataBackup).path, [
            'Settings',
            'Backup',
            'Data backup',
            'Metadata',
          ]);
        }
      }
    });

    test('lists testnet credentials in Danger Zone only on Testnet', () {
      final credentials = _englishItems(
        isSuperuser: true,
        environment: NetworkEnv.testnet,
      ).byId(SettingsItemId.testnetCredentials);

      expect(credentials.section, SettingsItemSection.experimental);
      expect(credentials.path, [
        'Settings',
        'Danger Zone',
        'Experimental',
        'Exchange testnet credentials',
      ]);
      expect(credentials.isSuperuser, isTrue);
    });

    test('lists regtest credentials in Danger Zone only on Regtest', () {
      for (final environment in NetworkEnv.values) {
        final items = _englishItems(
          isSuperuser: true,
          environment: environment,
        );
        expect(
          items.any((item) => item.id == SettingsItemId.regtestCredentials),
          environment == NetworkEnv.regtest,
        );
      }
      expect(
        searchSettings(
          _englishItems(isSuperuser: true, environment: NetworkEnv.regtest),
          'regtest login',
        ).first.id,
        SettingsItemId.regtestCredentials,
      );
    });

    test('matches a French title typed without its accents', () {
      final results = searchSettings(_frenchItems(), 'securite');

      expect(
        results.map((item) => item.id),
        contains(SettingsItemId.securityPin),
      );
    });

    test('matches a German title typed without its umlaut', () {
      final results = searchSettings(_germanItems(), 'wahrung');

      expect(results.map((item) => item.id), contains(SettingsItemId.currency));
    });

    test('matches a typographic apostrophe typed as a straight quote', () {
      final results = searchSettings(
        _frenchItems(),
        "confidentialite de l'ecran",
      );

      expect(
        results.map((item) => item.id),
        contains(SettingsItemId.screenPrivacy),
      );
    });

    test('matches a German keyword its German title does not contain', () {
      // The theme screen is labelled "Anzeige & Layout" in German, so the word
      // a user actually reaches for is only findable through the keywords.
      final results = searchSettings(_germanItems(), 'Dunkelmodus');

      expect(results.map((item) => item.id), contains(SettingsItemId.theme));
    });

    test('matches the restored German Tor keywords', () {
      final results = searchSettings(_germanItems(), 'Integriertes Tor');

      expect(results.map((item) => item.id), contains(SettingsItemId.tor));
    });

    test('folds the German sharp s to a double s', () {
      final items = [
        SettingsItem(
          id: SettingsItemId.currency,
          section: SettingsItemSection.general,
          title: 'Große Beträge',
          path: const ['Einstellungen', 'Große Beträge'],
          icon: IconData(0),
          open: (_) {},
        ),
      ];

      expect(
        searchSettings(items, 'grosse betrage').map((item) => item.id),
        contains(SettingsItemId.currency),
      );
    });

    test('permissions are found by their keywords', () {
      expect(
        searchSettings(_englishItems(), 'notifications').map((item) => item.id),
        contains(SettingsItemId.permissions),
      );
    });

    test('lists error reporting under Permissions', () {
      final errorReporting = _englishItems().byId(
        SettingsItemId.errorReporting,
      );

      expect(errorReporting.section, SettingsItemSection.permissions);
      expect(errorReporting.path, [
        'Settings',
        'App',
        'Security',
        'Permissions',
        'Send error reports',
      ]);
    });

    test('still reports no match for a query nothing contains', () {
      expect(searchSettings(_frenchItems(), 'zzz'), isEmpty);
    });

    test('finds amount input by both current and legacy titles', () {
      for (final query in ['Amount input', 'Default amount input']) {
        expect(
          searchSettings(_englishItems(), query).map((item) => item.id),
          contains(SettingsItemId.amountInput),
          reason: query,
        );
      }
      expect(
        searchSettings(_frenchItems(), 'Saisie montant').map((item) => item.id),
        contains(SettingsItemId.amountInput),
      );
    });

    // Some items exist only on some networks (Ark is regtest only), so the registry is the union over every network.
    test('every item id has one authoritative registry entry', () {
      final ids = <SettingsItemId>{};
      for (final environment in NetworkEnv.values) {
        final items = _englishItems(
          isSuperuser: true,
          isDevModeEnabled: true,
          environment: environment,
        );
        final unique = items.map((item) => item.id).toSet();
        expect(unique, hasLength(items.length), reason: environment.name);
        ids.addAll(unique);
      }

      expect(ids, SettingsItemId.values.toSet());
    });
  });
}

List<SettingsItem> _englishItems({
  bool isSuperuser = false,
  bool isDevModeEnabled = false,
  NetworkEnv environment = NetworkEnv.mainnet,
}) {
  final localization = SettingsLocalizationsEn();
  return buildSettingsItems(
    environment: environment,
    localization: localization,
    isSuperuser: isSuperuser,
    isDevModeEnabled: isDevModeEnabled,
    hasDataBackupFlag: true,
    dataBackupAvailable: true,
  );
}

List<SettingsItem> _frenchItems() {
  final localization = SettingsLocalizationsFr();
  return buildSettingsItems(
    environment: NetworkEnv.mainnet,
    localization: localization,
  );
}

List<SettingsItem> _germanItems() {
  final localization = SettingsLocalizationsDe();
  return buildSettingsItems(
    environment: NetworkEnv.mainnet,
    localization: localization,
  );
}
