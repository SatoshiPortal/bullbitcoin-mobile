import 'dart:io';
import 'dart:typed_data';

import 'package:address_view/address_view.dart';
import 'package:address_view/src/data/sync_address_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/labels.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';

import '../../../packages/sync/test/support/native_funding.dart'
    show fundBitcoinNativeStore;
import '../../../test/core_test/wallet/support/sync_spend_fixture.dart';
import '../../../test/core_test/wallet/support/wallet_model.dart';

class _Labels extends Mock implements Labels {}

class _Catalog extends Mock implements WalletCatalogPort {}

// Published BIP84 account xpub, with no private fixture material.
const _xpub =
    'tpubDC8msFGeGuwnKG9Upg7DM2b4DaRqg3CUZa5g8v2SRQ6K4NSkxUgd7HsL2XVWbVm39y'
    'BA4LAxysQAm397zwQSQoQgewGiYZqrA9DsP4zbQ1M';

void main() {
  const network = BitcoinNetwork.testnet;
  final key = WalletKey(id: 'address-view-fixture', network: network);
  const address = 'fixture-address';
  final book = AddressBook(
    receiveIndex: 0,
    changeIndex: -1,
    receive: const [
      DerivedAddress(keychain: Keychain.external, index: 0, address: address),
    ],
    change: const [],
  );

  SyncAddressRepository repository(Wallet wallet) {
    final labels = _Labels();
    when(() => labels.fetch(reference: address))
        .thenAnswer((_) async => const Ok([]));
    return SyncAddressRepository(
      labels: labels,
      loadWallet: (_) async => (await wallet.load()).map((_) => wallet),
      receive: (_, {bool advance = false}) =>
          throw StateError('Viewing addresses must not issue them'),
      issuedIndex: (_) async => const Ok(null),
    );
  }

  test('list includes all raw balances even when Labels is unknown', () async {
    final wallet = await testWallet(
      key: key,
      load: false,
      stale: true,
      addresses: book,
      coins: [
        BitcoinCoin(
          outpoint: (txId: 'funding', vout: 0),
          amountSat: BigInt.from(42),
          scriptPubkey: Uint8List(0),
          address: address,
          keychain: Keychain.external,
          confirmations: 1,
          frozen: true,
        ),
      ],
      frozen: const {(txId: 'funding', vout: 0)},
      freezeFailure: const SyncStorageFailure(),
    );
    expect(wallet.addresses.book.now.status, ValueStatus.notLoaded);
    expect(wallet.coins.all.now.status, ValueStatus.notLoaded);
    final listed = await repository(wallet).list(key, change: false);
    expect(wallet.snapshot?.coins, isNull);
    expect(wallet.snapshot?.utxos, hasLength(1));
    expect(
      listed,
      isA<Ok<List<WalletAddress>, AddressViewFailure>>()
          .having((ok) => ok.value.single.address, 'address', address)
          .having((ok) => ok.value.single.balanceSat, 'balance', 42),
    );
  });

  test('at reports a failed explicit derivation outside the book', () async {
    final wallet = await testWallet(key: key, load: false, addresses: book);
    expect(wallet.addresses.book.now.status, ValueStatus.notLoaded);
    expect(
      await repository(wallet).at(key, 1),
      _unavailable<WalletAddress>(const SyncNotFoundFailure()),
    );
    expect(wallet.addresses.book.now.status, ValueStatus.ready);
  });

  test('a failed cold load is not an empty address list', () async {
    final wallet = await testWallet(
      key: key,
      load: false,
      frameFailure: () => const SyncStorageFailure(),
    );
    expect(
      await repository(wallet).list(key, change: false),
      _unavailable<List<WalletAddress>>(const SyncStorageFailure()),
    );
    expect(wallet.addresses.book.now.status, ValueStatus.unavailable);
  });

  test(
    'an unknown history fee takes priority over unavailable coins',
    () async {
      const model = PublicBdkWalletModel(
        id: 'address-view-fee:regtest',
        network: BitcoinNetwork.regtest,
        externalDescriptor: 'wpkh($_xpub/0/*)',
        internalDescriptor: 'wpkh($_xpub/1/*)',
      );
      final directory = await Directory.systemTemp.createTemp('address-fee-');
      addTearDown(() => directory.delete(recursive: true));
      final fixture = await SyncSpendFixture.open(directory.path, model);
      addTearDown(fixture.close);
      expect(
        await fixture.runtime.receive(fixture.key),
        isA<Ok<({String address, int index}), SyncFailure>>(),
      );
      await fixture.close();
      fundBitcoinNativeStore(directory.path, fixture.descriptor);

      final catalog = _Catalog();
      when(() => catalog.find(fixture.key))
          .thenAnswer((_) async => Ok(fixture.descriptor));
      when(catalog.list).thenAnswer((_) async => Ok([fixture.descriptor]));
      final owner = Sync.foreground(
        documentsDirectory: directory.path,
        catalog: catalog,
        reservedAddresses: const NoReservedAddresses(),
        freezes: MemoryFreezeStore()..failure = const SyncStorageFailure(),
        inputReservations: NoInputReservations(),
        connections: const NoConnections(),
      );
      addTearDown(owner.close);
      final wallet = switch (await owner.wallet(fixture.key)) {
        Ok(:final value) => value,
        Err(:final failure) => fail(failure.logCode),
      };
      expect(await wallet.load(), isA<Ok<WalletRevision, SyncFailure>>());
      expect(wallet.history.now.status, ValueStatus.ready);
      expect(wallet.history.now.data?.single.feeSat, isNull);
      expect(wallet.history.now.data, hasLength(1));
      expect(wallet.addresses.book.now.data?.receive, isNotEmpty);
      expect(wallet.coins.all.now.status, ValueStatus.unavailable);
      expect(wallet.coins.all.now.failure, isA<SyncStorageFailure>());
      expect(
        await repository(wallet).list(fixture.key, change: false),
        _unavailable<List<WalletAddress>>(const SyncNeedsRepairFailure()),
      );
    },
  );
}

Matcher _unavailable<T>(SyncFailure failure) =>
    isA<Err<T, AddressViewFailure>>().having(
      (err) => err.failure,
      'failure',
      isA<AddressViewAddressesUnavailableFailure>().having(
        (mapped) => mapped.logMessage,
        'code',
        failure.logCode,
      ),
    );
