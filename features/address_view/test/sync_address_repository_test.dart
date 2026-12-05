import 'dart:typed_data';

import 'package:address_view/address_view.dart';
import 'package:address_view/src/data/sync_address_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/labels.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';

class _Labels extends Mock implements Labels {}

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

  test('list loads a cold wallet and includes frozen balances', () async {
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
    );
    expect(wallet.addresses.book.now.status, ValueStatus.notLoaded);
    expect(wallet.coins.all.now.status, ValueStatus.notLoaded);
    final listed = await repository(wallet).list(key, change: false);
    expect(wallet.coins.all.now.status, ValueStatus.stale);
    expect(
      listed,
      isA<Ok<List<WalletAddress>, AddressViewFailure>>()
          .having((ok) => ok.value.single.address, 'address', address)
          .having((ok) => ok.value.single.balanceSat, 'balance', 42),
    );
  });

  test('at skips notLoaded and reports the first derived failure', () async {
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
