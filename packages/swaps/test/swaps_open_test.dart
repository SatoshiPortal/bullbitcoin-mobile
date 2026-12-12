import 'package:drift/native.dart';
import 'package:electrum/setup.dart';
import 'package:fees/fees.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart' as settings;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swaps/swaps.dart';
import 'package:sync/setup.dart';

class _Preferences extends Mock implements settings.Preferences {}

class _Electrum extends Mock implements ElectrumServersPort {}

class _Chain extends Mock implements WalletConnectionPort {}

class _Fees extends Mock implements Fees {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final configured in [false, true]) {
    test(
      'open admits regtest only with a supplied profile ($configured)',
      () async {
        SharedPreferences.setMockInitialValues({});
        FakeSecureStoragePlatform().install();
        final prefs = _Preferences();
        when(prefs.fetch).thenAnswer(
          (_) async => const Ok(
            settings.SettingsEntity(
              environment: settings.Environment.regtest,
              bitcoinUnit: BitcoinUnit.sats,
              currencyCode: 'CAD',
            ),
          ),
        );
        final database = BoltzSwapsDatabase(NativeDatabase.memory());
        addTearDown(database.close);
        final opened = await Swaps.open(
          database: database,
          preferences: prefs,
          secrets: Secrets(
            authority: unlockedSessionAuthority(),
            scratchDirectory: () async => '/unused',
          ),
          electrum: _Electrum(),
          connections: _Chain(),
          fees: _Fees(),
          wallets: (_) async => throw StateError('open must not read wallets'),
          defaultBitcoinFingerprint: (_) async =>
              throw StateError('open must not derive a key'),
          newAddressFor: (_) async => throw StateError('no address expected'),
          walletTx: (_, {required walletId}) async => null,
          walletTxs: (_, {bool sync = false}) async => const [],
          regtestProfileResolver: () => configured
              ? RegtestProfile.forRegtest(host: '[::1]', defines: const {})
              : null,
        );
        if (configured) {
          expect(opened, isA<Ok<Swaps, SwapsFailure>>());
          if (opened case Ok(:final value)) {
            addTearDown(value.close);
            expect(
              await value.readServer(),
              isA<
                    Ok<
                      ({SwapServer server, NetworkEnv environment}),
                      SwapsFailure
                    >
                  >()
                  .having(
                    (result) => result.value.server.host,
                    'server',
                    'http://[::1]:9001/v2',
                  )
                  .having(
                    (result) => result.value.environment,
                    'environment',
                    NetworkEnv.regtest,
                  ),
            );
          }
        } else {
          expect(
            opened,
            isA<Err<Swaps, SwapsFailure>>().having(
              (result) => result.failure,
              'failure',
              isA<SwapsUnsupportedNetworkFailure>(),
            ),
          );
        }
      },
    );
  }

  test('open owns one engine and the historical autoswap rows', () async {
    SharedPreferences.setMockInitialValues({});
    FakeSecureStoragePlatform().install();
    final prefs = _Preferences();
    var environment = settings.Environment.mainnet;
    when(prefs.fetch).thenAnswer(
      (_) async => Ok(
        settings.SettingsEntity(
          environment: environment,
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'CAD',
        ),
      ),
    );
    final database = BoltzSwapsDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final opened = await Swaps.open(
      database: database,
      preferences: prefs,
      secrets: Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => '/unused',
      ),
      electrum: _Electrum(),
      connections: _Chain(),
      fees: _Fees(),
      wallets: (_) async => throw StateError('open must not read wallets'),
      defaultBitcoinFingerprint: (_) async =>
          throw StateError('open must not derive a key'),
      newAddressFor: (_) async => throw StateError('no address expected'),
      walletTx: (_, {required walletId}) async => null,
      walletTxs: (_, {bool sync = false}) async => const [],
    );
    expect(opened, isA<Ok<Swaps, SwapsFailure>>());
    final swaps = (opened as Ok<Swaps, SwapsFailure>).value;
    addTearDown(swaps.close);
    expect(swaps.store, same(swaps.resolver));
    expect(swaps.store, same(swaps.boltz));
    expect(swaps.watcher.isRunning, isFalse);

    const mainnet = AutoSwap(enabled: false, balanceThresholdSats: 110000);
    const testnet = AutoSwap(enabled: false, balanceThresholdSats: 210000);
    expect(
      await swaps.saveAutoSwap(mainnet, network: LiquidNetwork.mainnet),
      isA<Ok>(),
    );
    // The environment moves on between the writes. Neither call resolves it,
    // so no save can land on another network's row.
    environment = settings.Environment.testnet;
    expect(
      await swaps.saveAutoSwap(testnet, network: LiquidNetwork.testnet),
      isA<Ok>(),
    );
    expect(
      (await swaps.readAutoSwap(network: LiquidNetwork.testnet) as Ok).value,
      testnet,
    );

    // Regtest keeps settings of its own: disabled defaults until configured,
    // never another network's consent or recipient.
    environment = settings.Environment.regtest;
    expect(
      (await swaps.readAutoSwap(network: LiquidNetwork.regtest) as Ok).value,
      const AutoSwap(enabled: false),
    );
    const regtest = AutoSwap(enabled: false, balanceThresholdSats: 310000);
    expect(
      await swaps.saveAutoSwap(regtest, network: LiquidNetwork.regtest),
      isA<Ok>(),
    );
    expect(
      (await swaps.readAutoSwap(network: LiquidNetwork.regtest) as Ok).value,
      regtest,
    );
    // Every network still holds exactly what was written to it.
    expect(
      (await swaps.readAutoSwap(network: LiquidNetwork.mainnet) as Ok).value,
      mainnet,
    );
    expect(
      (await swaps.readAutoSwap(network: LiquidNetwork.testnet) as Ok).value,
      testnet,
    );
    final closing = swaps.close();
    expect(swaps.close(), same(closing));
    await closing;
    final _ = await database.select(database.autoSwap).get();
  });
}
