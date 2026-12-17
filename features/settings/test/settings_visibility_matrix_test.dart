import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:settings/generated/l10n/settings_localizations_en.dart';
import 'package:settings/src/settings_hub_bindings.dart';
import 'package:settings/testing.dart';

void main() {
  final loc = SettingsLocalizationsEn();
  for (final superuser in [false, true]) {
    for (final experimental in [false, true]) {
      for (final network in [
        NetworkEnv.mainnet,
        NetworkEnv.testnet,
        NetworkEnv.regtest,
      ]) {
        for (final dataBackupInJournal in [false, true]) {
          test(
            'catalogue: $network, unlocked=$superuser, experimental=$experimental, data backup=$dataBackupInJournal',
            () {
              final publicNetwork = network != NetworkEnv.regtest;
              final developer = superuser && experimental;
              final items = buildSettingsItems(
                localization: loc,
                environment: network,
                isSuperuser: superuser,
                isDevModeEnabled: experimental,
                hasDataBackupFlag: true,
                dataBackupAvailable: developer && dataBackupInJournal,
              );
              final root = [
                SettingsItemId.appSettings,
                SettingsItemId.backup,
                SettingsItemId.walletSettings,
                if (publicNetwork) SettingsItemId.exchange,
                SettingsItemId.servicesStatus,
                SettingsItemId.about,
                if (superuser) SettingsItemId.dangerZone,
              ];
              expect(
                items
                    .inSection(SettingsItemSection.root)
                    .map((item) => item.id),
                root,
              );
              expect(
                items.map((item) => item.id),
                unorderedEquals([
                  ...root,
                  SettingsItemId.recoveryPhrase,
                  SettingsItemId.encryptedVault,
                  if (developer && dataBackupInJournal)
                    SettingsItemId.dataBackup,
                  SettingsItemId.labels,
                  SettingsItemId.transactionHistory,
                  SettingsItemId.termsOfService,
                  SettingsItemId.sourceCode,
                  SettingsItemId.logs,
                  SettingsItemId.importWallet,
                  SettingsItemId.broadcastTransaction,
                  if (!publicNetwork) SettingsItemId.ark,
                  if (publicNetwork && developer) SettingsItemId.sp,
                  SettingsItemId.payjoin,
                  SettingsItemId.swaps,
                  SettingsItemId.electrum,
                  if (publicNetwork) ...[
                    SettingsItemId.mempool,
                    SettingsItemId.feeSource,
                  ],
                  SettingsItemId.language,
                  SettingsItemId.currency,
                  SettingsItemId.bitcoinUnit,
                  SettingsItemId.amountInput,
                  SettingsItemId.quickActions,
                  SettingsItemId.securityPin,
                  SettingsItemId.tor,
                  SettingsItemId.screenPrivacy,
                  SettingsItemId.theme,
                  SettingsItemId.paymentAnimations,
                  SettingsItemId.errorReporting,
                  SettingsItemId.permissions,
                  if (superuser) ...[
                    SettingsItemId.devMode,
                    SettingsItemId.testnetMode,
                    SettingsItemId.seedViewer,
                    if (experimental) ...[
                      SettingsItemId.bip85,
                      SettingsItemId.dataBackupFlag,
                    ],
                    if (network == NetworkEnv.testnet)
                      SettingsItemId.testnetCredentials,
                  ],
                ]),
              );

              for (final websiteOnly in [false, true]) {
                for (final signedIn in [false, true]) {
                  final environment = network == NetworkEnv.testnet
                      ? ExchangeEnvironment.testnet
                      : ExchangeEnvironment.mainnet;
                  final entries = SettingsHubBindings.exchangeSectionEntries(
                    loc,
                    access: signedIn
                        ? ExchangeAccessSignedIn(
                            ExchangeSession(
                              environment: environment,
                              epoch: 1,
                              sessionId: 'fixture',
                            ),
                          )
                        : ExchangeAccessSignedOut(environment),
                    exchangeVisible: items.any(
                      (item) => item.id == SettingsItemId.exchange,
                    ),
                    websiteOnly: websiteOnly,
                  );
                  expect(
                    entries.isNotEmpty,
                    publicNetwork && signedIn && !websiteOnly,
                  );
                  expect(entries.every((entry) => !entry.showOnHome), isTrue);
                }
              }
            },
          );
        }
      }
    }
  }
}
