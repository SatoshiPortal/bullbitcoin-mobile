import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:settings/src/settings_hub_bindings.dart';
import 'package:settings/testing.dart';

void main() {
  final loc = SettingsLocalizationsEn();
  test('Exchange hub copy distinguishes confirmed access states', () {
    const environment = ExchangeEnvironment.mainnet;
    const session = ExchangeSession(
      environment: environment,
      epoch: 1,
      sessionId: 'fixture',
    );
    expect(SettingsHubBindings.exchangeStatus(loc, null), isNull);
    expect(
      SettingsHubBindings.exchangeStatus(loc, const ExchangeAccessResolving()),
      isNull,
    );
    expect(
      SettingsHubBindings.exchangeStatus(loc, const ExchangeAccessUnreadable()),
      isNull,
    );
    expect(
      SettingsHubBindings.exchangeStatus(
        loc,
        const ExchangeAccessCredentialUnreadable(environment),
      ),
      isNull,
    );
    expect(
      SettingsHubBindings.exchangeStatus(loc, const ExchangeAccessDisabled()),
      'Off',
    );
    expect(
      SettingsHubBindings.exchangeStatus(
        loc,
        const ExchangeAccessSignedOut(environment),
      ),
      'On',
    );
    expect(
      SettingsHubBindings.exchangeStatus(
        loc,
        const ExchangeAccessSignedIn(session),
      ),
      'On',
    );
    expect(
      SettingsHubBindings.exchangeStatus(
        loc,
        const ExchangeAccessExpiring(session),
      ),
      'On',
    );
    expect(
      SettingsHubBindings.exchangeStatus(
        loc,
        const ExchangeAccessSignOutIncomplete(),
      ),
      isNull,
    );
  });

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
              expect(
                items
                    .inOrder(SettingsItemSection.payments, const [
                      SettingsItemId.feeSource,
                      SettingsItemId.payjoin,
                      SettingsItemId.swaps,
                    ])
                    .map((item) => item.id),
                [
                  if (publicNetwork) SettingsItemId.feeSource,
                  SettingsItemId.payjoin,
                  SettingsItemId.swaps,
                ],
              );
              expect(
                items
                    .inSection(SettingsItemSection.dataBackup)
                    .map((item) => item.id),
                [
                  if (developer && dataBackupInJournal)
                    SettingsItemId.dataBackup,
                  SettingsItemId.labels,
                  SettingsItemId.transactionHistory,
                ],
              );
              expect(
                items
                    .inSection(SettingsItemSection.payments)
                    .map((item) => item.id),
                isNot(
                  anyOf(
                    contains(SettingsItemId.ark),
                    contains(SettingsItemId.sp),
                  ),
                ),
              );
              if (publicNetwork && developer) {
                final silent = items.byId(SettingsItemId.sp);
                expect(silent.section, SettingsItemSection.experimental);
                expect(silent.path, [
                  'Settings',
                  'Danger Zone',
                  'Experimental',
                  'Silent Payments',
                ]);
              }
              final root = [
                SettingsItemId.appSettings,
                SettingsItemId.backup,
                SettingsItemId.walletSettings,
                SettingsItemId.exchange,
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
                  if (!publicNetwork && developer) SettingsItemId.ark,
                  if (developer) SettingsItemId.sp,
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
                  SettingsItemId.shortcuts,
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
                    if (network == NetworkEnv.regtest)
                      SettingsItemId.regtestCredentials,
                  ],
                ]),
              );

              for (final websiteOnly in [false, true]) {
                for (final signedIn in [false, true]) {
                  final environment = switch (network) {
                    NetworkEnv.testnet => ExchangeEnvironment.testnet,
                    NetworkEnv.regtest => ExchangeEnvironment.regtest,
                    _ => ExchangeEnvironment.mainnet,
                  };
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
                  expect(entries.isNotEmpty, signedIn && !websiteOnly);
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
