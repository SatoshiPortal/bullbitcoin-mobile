import 'dart:typed_data';

import 'package:bull_exchange/src/payin/app_wallet_max.dart';
import 'package:bull_exchange/src/payin/app_wallet_funds.dart';
import 'package:bull_exchange/src/payin/app_wallet.dart';
import 'package:bull_exchange/src/payin/app_wallets.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart' show PayinFromAppWallet;
import 'package:fees/fees.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sync/sync.dart' show BitcoinCoin, Coin, Keychain;

class _Inventory extends Mock implements WalletInventory {}

class _Fees extends Mock implements Fees {}

WalletRegistration _wallet(
  String id,
  Network network, {
  WalletSigner signer = WalletSigner.local,
  ScriptType scriptType = ScriptType.bip84,
  String? label,
  bool isDefault = false,
}) => walletRegistrationForTesting(
  id: id,
  network: network,
  signer: signer,
  scriptType: scriptType,
  label: label,
  isDefault: isDefault,
);

Coin _coin(int sats, {bool frozen = false}) => BitcoinCoin(
  outpoint: (txId: 'tx-$sats', vout: 0),
  amountSat: BigInt.from(sats),
  scriptPubkey: Uint8List(0),
  address: null,
  keychain: Keychain.external,
  confirmations: 1,
  frozen: frozen,
);

/// Fastest at [satPerVbyte]; the other levels are never read for Max.
FeeOptions _fees(int satPerVbyte) {
  final rate = RelativeFee(satPerVbyte * 250);
  return FeeOptions(fastest: rate, economic: rate, slow: rate, minRelay: rate);
}

void main() {
  late _Inventory inventory;
  late _Fees fees;

  setUp(() {
    inventory = _Inventory();
    fees = _Fees();
  });

  group('appWalletsOf', () {
    void list(Network network, List<WalletRegistration> wallets) =>
        when(() => inventory.walletsForNetwork(network))
            .thenAnswer((_) async => Ok(walletSelectionForTesting(wallets)));

    test('lists the wallets this device signs for, on both rails', () async {
      list(BitcoinNetwork.mainnet, [
        _wallet('b-1', BitcoinNetwork.mainnet, label: 'Savings'),
        _wallet('b-watch', BitcoinNetwork.mainnet, signer: WalletSigner.none),
        _wallet('b-hw', BitcoinNetwork.mainnet, signer: WalletSigner.remote),
      ]);
      list(LiquidNetwork.mainnet, [
        _wallet('l-1', LiquidNetwork.mainnet, isDefault: true),
      ]);

      final wallets = await appWalletsOf(
        inventory: inventory,
        environment: ExchangeEnvironment.mainnet,
        coins: (_) async => null,
      )();

      expect(wallets, isNotNull);
      final listed = wallets ?? const <AppWallet>[];
      expect(listed.map((w) => (w.walletId, w.rail)), [
        ('b-1', BtcNetwork.bitcoin),
        ('l-1', BtcNetwork.liquid),
      ]);
      expect(listed.first.label, 'Savings');
      expect(listed.last.isDefault, isTrue);
    });

    test('each wallet comes with its unfrozen balance, when read', () async {
      list(BitcoinNetwork.mainnet, [
        _wallet('b-1', BitcoinNetwork.mainnet),
        _wallet('unread', BitcoinNetwork.mainnet),
      ]);
      list(LiquidNetwork.mainnet, const []);

      final wallets = await appWalletsOf(
        inventory: inventory,
        environment: ExchangeEnvironment.mainnet,
        coins: (id) async => id == 'b-1'
            ? [_coin(100000), _coin(50000), _coin(900000, frozen: true)]
            : null,
      )();

      expect(wallets?.map((w) => w.balanceSats), [150000, null]);
    });

    test('the testnet exchange reads the testnet wallets', () async {
      list(BitcoinNetwork.testnet, [_wallet('t-1', BitcoinNetwork.testnet)]);
      list(LiquidNetwork.testnet, const []);

      final wallets = await appWalletsOf(
        inventory: inventory,
        environment: ExchangeEnvironment.testnet,
        coins: (_) async => null,
      )();

      expect(wallets?.single.walletId, 't-1');
      verifyNever(() => inventory.walletsForNetwork(BitcoinNetwork.mainnet));
    });

    test('a rail that cannot be listed gives no list at all', () async {
      list(BitcoinNetwork.mainnet, [_wallet('b-1', BitcoinNetwork.mainnet)]);
      when(() => inventory.walletsForNetwork(LiquidNetwork.mainnet))
          .thenAnswer((_) async => const Err(UnreadableWalletFailure()));

      final wallets = await appWalletsOf(
        inventory: inventory,
        environment: ExchangeEnvironment.mainnet,
        coins: (_) async => null,
      )();

      expect(wallets, isNull);
    });
  });

  group('appWalletMaxOf', () {
    const source = PayinFromAppWallet('b-1', BtcNetwork.bitcoin);

    void wallet(WalletRegistration registration) =>
        when(() => inventory.readWallet(registration.id))
            .thenAnswer((_) async => Ok(registration));

    void rate(Network network, FeeOptions options) =>
        when(() => fees.estimate(network)).thenAnswer((_) async => Ok(options));

    Future<AppWalletFunds> funds(List<Coin>? coins) => appWalletFundsOf(
      inventory: inventory,
      coins: (_) async => coins,
      fees: fees,
    )(source);

    Future<int?> max(List<Coin>? coins, {PayinFromAppWallet from = source}) =>
        appWalletMaxOf(
          appWalletFundsOf(
            inventory: inventory,
            coins: (_) async => coins,
            fees: fees,
          ),
        )(from);

    test('the unfrozen coins less the reserve at the fastest rate', () async {
      wallet(_wallet('b-1', BitcoinNetwork.mainnet));
      rate(BitcoinNetwork.mainnet, _fees(10));

      final sats = await max([
        _coin(100000),
        _coin(50000),
        _coin(900000, frozen: true),
      ]);

      // The frozen coin is neither counted nor paid for; 2 500 sat/kwu is
      // 10 sat/vB.
      expect(
        sats,
        appWalletMaxSat(
          spendable: [BigInt.from(100000), BigInt.from(50000)],
          rail: BtcNetwork.bitcoin,
          scriptType: ScriptType.bip84,
          satPerVbyte: 10,
        ),
      );
      expect(sats, lessThan(150000));
    });

    test('the reserve follows the wallet script type', () async {
      rate(BitcoinNetwork.mainnet, _fees(10));
      wallet(_wallet('b-1', BitcoinNetwork.mainnet));
      final segwit = await max([_coin(100000)]);
      wallet(
        _wallet('b-1', BitcoinNetwork.mainnet, scriptType: ScriptType.bip44),
      );
      final legacy = await max([_coin(100000)]);

      expect(segwit, isNotNull);
      expect(legacy, isNotNull);
      expect(legacy ?? 0, lessThan(segwit ?? 0));
    });

    test('a Liquid wallet is read at the Liquid rate', () async {
      const liquid = PayinFromAppWallet('l-1', BtcNetwork.liquid);
      wallet(_wallet('l-1', LiquidNetwork.mainnet));
      rate(LiquidNetwork.mainnet, _fees(1));

      final sats = await max([_coin(100000)], from: liquid);

      expect(
        sats,
        appWalletMaxSat(
          spendable: [BigInt.from(100000)],
          rail: BtcNetwork.liquid,
          scriptType: ScriptType.bip84,
          satPerVbyte: 1,
        ),
      );
      verifyNever(() => fees.estimate(BitcoinNetwork.mainnet));
    });

    test('a wallet this device does not sign for has no max', () async {
      wallet(
        _wallet('b-1', BitcoinNetwork.mainnet, signer: WalletSigner.remote),
      );

      expect(await max([_coin(100000)]), isNull);
      verifyNever(() => fees.estimate(BitcoinNetwork.mainnet));
    });

    test('an unreadable wallet has no max', () async {
      when(() => inventory.readWallet('b-1'))
          .thenAnswer((_) async => const Err(UnreadableWalletFailure()));

      expect(await max([_coin(100000)]), isNull);
    });

    test('no fee rate, or only an absolute fee, has no max', () async {
      wallet(_wallet('b-1', BitcoinNetwork.mainnet));
      when(() => fees.estimate(BitcoinNetwork.mainnet))
          .thenAnswer((_) async => const Err(FeeEstimateUnavailableFailure()));
      expect(await max([_coin(100000)]), isNull);

      const rateOf = RelativeFee(2500);
      rate(
        BitcoinNetwork.mainnet,
        const FeeOptions(
          fastest: AbsoluteFee(500),
          economic: rateOf,
          slow: rateOf,
          minRelay: rateOf,
        ),
      );
      expect(await max([_coin(100000)]), isNull);
    });

    test('unreadable coins, or coins the reserve eats, have no max', () async {
      wallet(_wallet('b-1', BitcoinNetwork.mainnet));
      rate(BitcoinNetwork.mainnet, _fees(10));

      expect(await max(null), isNull);
      expect(await max([_coin(300)]), isNull);
      expect(await max([_coin(100000, frozen: true)]), isNull);
    });

    // Continue reads the same wallet: a read that fails is never an empty
    // balance, which would block the sale with "up to 0".
    test('the funds of a wallet that cannot be read are unreadable', () async {
      when(() => inventory.readWallet('b-1'))
          .thenAnswer((_) async => const Err(UnreadableWalletFailure()));
      expect(await funds([_coin(100000)]), const AppWalletUnreadable());

      wallet(_wallet('b-1', BitcoinNetwork.mainnet));
      rate(BitcoinNetwork.mainnet, _fees(10));
      expect(await funds(null), const AppWalletUnreadable());
    });

    // A fee outage must not switch the check off: the balance needs no rate,
    // so an amount above it is still caught on the amount.
    test('without a fee rate the balance is still read, with no max', () async {
      wallet(_wallet('b-1', BitcoinNetwork.mainnet));
      when(() => fees.estimate(BitcoinNetwork.mainnet))
          .thenAnswer((_) async => const Err(FeeEstimateUnavailableFailure()));

      expect(
        await funds([_coin(100000), _coin(5000, frozen: true)]),
        const AppWalletBalance(balanceSats: 100000, maxSats: null),
      );
      expect(await max([_coin(100000)]), isNull);
    });

    test('the funds read hold the balance and the max', () async {
      wallet(_wallet('b-1', BitcoinNetwork.mainnet));
      rate(BitcoinNetwork.mainnet, _fees(10));

      final read = await funds([_coin(100000), _coin(900000, frozen: true)]);
      expect(
        read,
        AppWalletBalance(
          balanceSats: 100000,
          maxSats: appWalletMaxSat(
            spendable: [BigInt.from(100000)],
            rail: BtcNetwork.bitcoin,
            scriptType: ScriptType.bip84,
            satPerVbyte: 10,
          ),
        ),
      );
      // The reserve may take everything; the balance is still known.
      expect(
        await funds([_coin(300)]),
        const AppWalletBalance(balanceSats: 300, maxSats: null),
      );
    });
  });
}
