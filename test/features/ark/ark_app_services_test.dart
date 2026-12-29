import 'dart:typed_data';

import 'package:address_view/address_view.dart';
import 'package:ark/ark.dart' show ArkAccountId, ArkExitFee;
import 'package:bull_ark/ark_foreground_setup.dart';
import 'package:bull_ark/ark_wallet_setup.dart' show WalletArkExitDestination;
import 'package:bull_ark/ark_setup.dart';
import 'package:bull_ark/ark_ui_setup.dart'
    show ArkDefaultSourceWallet, ArkNamedSourceWallet, ArkSourceWalletName;
import 'package:fees/fees.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:spend/spend.dart';
import 'package:spend/testing.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show testRevision;

class _AddressView extends Mock implements AddressView {}

class _Inventory extends Mock implements WalletInventory {}

class _Fees extends Mock implements Fees {}

class _Connections extends Mock implements WalletConnectionPort {}

class _Catalog extends Mock implements WalletCatalogPort {}

const _fastest = RelativeFee(350);
const fundingWalletId = '[00112233/84h/1h/0h]:regtest';
final fundingKey = WalletKey(
  id: fundingWalletId,
  network: BitcoinNetwork.regtest,
);
final account = ArkAccountId(
  parent: Fingerprint('00112233'),
  network: BitcoinNetwork.regtest,
  serverIdentity: 'server',
);

final class _Spend extends FakeSpend {
  final List<String> calls;
  final prepared = SpendFixtures.preparedBitcoin(
    unsignedPsbt: 'unsigned-fixture',
    fee: Sats.fromInt(1),
  );
  final signed = SpendFixtures.signedBitcoin(
    'signed-fixture',
    native: UnsignedSpend(
      revision: testRevision(key: fundingKey),
      encoded: 'unsigned-fixture',
      inputs: const [],
    ).signed(SignedBitcoinTransaction(Uint8List.fromList([1, 2]))),
  );
  SpendFailure? prepareFailure;
  SpendFailure? signFailure;
  SpendFailure? broadcastFailure;

  _Spend(this.calls);

  SpendFeeAnchor? anchor;

  @override
  Future<Result<PreparedBitcoinSpend, SpendFailure>> prepareBitcoinFeeFor({
    required String walletId,
    required SpendFeeAnchor anchor,
  }) async {
    calls.add('prepare');
    expect(walletId, fundingWalletId);
    this.anchor = anchor;
    return switch (prepareFailure) {
      final failure? => Err(failure),
      null => Ok(prepared),
    };
  }

  @override
  Future<Result<SignedBitcoinSpend, SpendFailure>> signBitcoin({
    required PreparedBitcoinSpend prepared,
  }) async {
    calls.add('sign');
    expect(prepared, same(this.prepared));
    return switch (signFailure) {
      final failure? => Err(failure),
      null => Ok(signed),
    };
  }

  @override
  Future<Result<SpendBroadcastReceipt, SpendFailure>> broadcastBitcoin(
    SignedBitcoinSpend signed,
  ) async {
    calls.add('broadcast');
    expect(signed, same(this.signed));
    return switch (broadcastFailure) {
      final failure? => Err(failure),
      null => const Ok((txid: 'published', durable: true)),
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  registerFallbackValue(fundingKey);
  late GetIt locator;
  late _AddressView addressView;
  late _Inventory inventory;
  late _Fees fees;
  late _Catalog catalog;
  late List<String> calls;
  late List<WalletKey> synced;
  late _Spend spend;
  late Future<ArkSourceWalletName?> Function(String) walletName;
  late ArkExitFeePort exitFees;
  late Result<WalletRegistration, SecretFailure> selection;
  late bool throwDuringSync;
  late ElectrumSync electrum;
  late _Connections connections;
  late Future<void> Function()? waitForSync;
  late Future<void> Function()? waitForFee;
  late int spendLookups;

  void showRow({
    String id = fundingWalletId,
    bool isDefault = false,
    String? label,
  }) {
    selection = Ok(
      walletRegistrationForTesting(
        id: id,
        network: BitcoinNetwork.regtest,
        isDefault: isDefault,
        label: label,
      ),
    );
  }

  setUp(() {
    locator = GetIt.asNewInstance();
    addTearDown(locator.reset);
    addressView = _AddressView();
    inventory = _Inventory();
    catalog = _Catalog();
    calls = [];
    synced = [];
    spend = _Spend(calls);
    throwDuringSync = false;
    selection = const Err(WalletRegistrationNotFoundFailure());
    fees = _Fees();
    connections = _Connections();
    electrum = ElectrumSync(
      connections: connections,
      documentsDirectory: () => throw StateError('No native store expected'),
      readRevision: (_) => throw StateError('No native revision expected'),
    );
    waitForSync = null;
    waitForFee = null;
    spendLookups = 0;
    locator
      ..registerSingleton<AddressView>(addressView)
      ..registerSingleton<WalletInventory>(inventory)
      ..registerSingleton<WalletCatalogPort>(catalog)
      ..registerSingleton(ForegroundWalletSynchronization(electrum))
      ..registerSingleton<Fees>(fees)
      ..registerLazySingleton<Spend>(() {
        spendLookups++;
        return spend;
      });
    when(() => inventory.readWallet(fundingWalletId)).thenAnswer((_) async {
      calls.add('inventory');
      return selection;
    });
    when(() => catalog.find(any())).thenAnswer((invocation) async {
      calls.add('pre-sync');
      synced.add(invocation.positionalArguments.single as WalletKey);
      await waitForSync?.call();
      if (throwDuringSync) throw const FormatException('sync unavailable');
      return const Err(SyncConnectionFailure());
    });
    when(() => fees.estimate(BitcoinNetwork.regtest)).thenAnswer((_) async {
      calls.add('regtest fee');
      await waitForFee?.call();
      return const Ok(
        FeeOptions(
          fastest: _fastest,
          economic: RelativeFee(100),
          slow: RelativeFee(50),
          minRelay: RelativeFee(25),
        ),
      );
    });
    final services = arkWalletAppServices(
      locator,
      labelExitFee: (walletId, {address, transactionId}) async {
        calls.add('label $walletId $transactionId');
        return const Ok(null);
      },
    );
    walletName =
        services.walletName ?? fail('Missing Ark wallet-name callback');
    exitFees =
        services.exitFees?.call((_) async => const Ok(fundingWalletId)) ??
        fail('Missing Ark exit fees');
  });

  test('an invisible row has no name or Spend lookup', () async {
    expect(await walletName(fundingWalletId), isNull);
    expect(spendLookups, 0);
  });

  test(
    'default wins over a label, and a nonblank label keeps whitespace',
    () async {
      showRow(isDefault: true, label: 'custom');
      expect(await walletName(fundingWalletId), isA<ArkDefaultSourceWallet>());
      showRow(label: '  custom  ');
      expect(
        await walletName(fundingWalletId),
        isA<ArkNamedSourceWallet>().having((n) => n.name, 'name', '  custom  '),
      );
    },
  );

  test(
    'a blank label falls back to the ID without only its terminal suffix',
    () async {
      showRow(id: 'origin:regtest:segment:regtest', label: '  ');
      expect(
        await walletName(fundingWalletId),
        isA<ArkNamedSourceWallet>().having(
          (n) => n.name,
          'name',
          'origin:regtest:segment',
        ),
      );
      showRow(id: 'origin:regtest:segment');
      expect(
        await walletName(fundingWalletId),
        isA<ArkNamedSourceWallet>().having(
          (n) => n.name,
          'name',
          'origin:regtest:segment',
        ),
      );
    },
  );

  for (final failure in [
    const UnreadableWalletFailure(),
    const UseSecretFailure('access changed'),
    const FetchSecretFailure(),
  ]) {
    test(
      '${failure.runtimeType} fails rather than returning a generic name',
      () async {
        selection = Err(failure);
        await expectLater(walletName(fundingWalletId), throwsException);
      },
    );
  }

  test('the wallet that pays exit fees is brought up to date first', () async {
    showRow();
    for (final throws in [false, true]) {
      throwDuringSync = throws;
      await exitFees.synchronize(account);
    }
    expect(synced, [fundingKey, fundingKey]);
    selection = const Err(WalletRegistrationNotFoundFailure());
    await exitFees.synchronize(account);
    expect(synced, hasLength(2));
    expect(spendLookups, 0);
  });

  group('paying an exit fee', () {
    final fee = ArkExitFee(
      exitTxid: 'ab' * 32,
      anchor: (txId: 'ab' * 32, vout: 1),
      anchorAmount: Sats.fromInt(3),
      feeByCoins: [Sats.fromInt(300), Sats.fromInt(400)],
    );
    late Result<bool, ArkFailure> relayed;
    setUp(() => relayed = const Ok(true));
    Future<Result<bool, ArkFailure>> pay() => exitFees.pay(
      account,
      fee,
      broadcast: (child, cost) async {
        calls.add('relay $child');
        return relayed;
      },
    );

    bool? paid(Result<bool, ArkFailure> result) => switch (result) {
      Ok(:final value) => value,
      Err() => null,
    };

    test('relays the signed payment with the exit, then records it', () async {
      expect(paid(await pay()), true);
      expect(calls, [
        'prepare',
        'sign',
        'relay [1, 2]',
        'broadcast',
        'label $fundingWalletId published',
      ]);
      expect(spend.anchor!.outpoint, fee.anchor);
      expect(spend.anchor!.amountSat, 3);
      expect(spend.anchor!.feeSatByCoins, [300, 400]);
    });

    test('a payment whose coins were spent is not recorded', () async {
      relayed = const Ok(false);
      expect(paid(await pay()), false);
      expect(calls, isNot(contains('broadcast')));
    });

    test('a payment the wallet could not record says so', () async {
      spend.broadcastFailure = const SpendBroadcastOutcomeUnknownFailure();
      expect(paid(await pay()), false);
    });

    test('a refused relay is reported and records nothing', () async {
      relayed = const Err(ArkNetworkUnavailableFailure());
      expect(await pay(), isA<Err<bool, ArkFailure>>());
      expect(calls, isNot(contains('broadcast')));
    });

    for (final (prepare, sign, expected) in [
      (
        const SpendDeveloperAuthorizationFailure(),
        null,
        isA<ArkServiceUnavailableFailure>(),
      ),
      (
        null,
        const SpendSigningRefusedFailure(),
        isA<ArkServiceUnavailableFailure>(),
      ),
      for (final failure in [
        const SpendInsufficientFundsFailure(),
        const SpendInsufficientFundsForFeesFailure(),
        const SpendNoSpendableInputsFailure(),
      ])
        (failure, null, isA<ArkPaymentInsufficientFundsFailure>()),
    ]) {
      test('${prepare ?? sign} is refused before the relay', () async {
        spend.prepareFailure = prepare;
        spend.signFailure = sign;
        expect(
          await pay(),
          isA<Err<bool, ArkFailure>>().having((r) => r.failure, '', expected),
        );
        expect(calls.where((call) => call.startsWith('relay')), isEmpty);
      });
    }
  });

  test(
    'the admitted account gets a fresh address from its bound source',
    () async {
      final now = DateTime.utc(2026);
      when(
        () => addressView.receiveAddress(
          walletId: fundingWalletId,
          advance: true,
        ),
      ).thenAnswer(
        (_) async => Ok(
          WalletAddress(
            walletId: fundingWalletId,
            index: 7,
            address: 'fresh-address',
            createdAt: now,
            updatedAt: now,
          ),
        ),
      );
      final account = ArkAccountId(
        parent: Fingerprint('00112233'),
        network: BitcoinNetwork.regtest,
        serverIdentity: 'server',
      );
      final nextAddress = arkWalletAppServices(locator).nextReceiveAddress;
      final destination = WalletArkExitDestination(
        sourceWallet: (id) async => id == account
            ? const Ok(fundingWalletId)
            : const Err(ArkServiceUnavailableFailure()),
        nextAddress: nextAddress ?? fail('Missing Ark receive callback'),
      );
      expect(
        await destination.secureBitcoinAddress(account),
        isA<Ok<String, ArkFailure>>().having(
          (r) => r.value,
          'address',
          'fresh-address',
        ),
      );
      verify(
        () => addressView.receiveAddress(
          walletId: fundingWalletId,
          advance: true,
        ),
      ).called(1);
      expect(spendLookups, 0);
    },
  );
}
