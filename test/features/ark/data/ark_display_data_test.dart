import 'dart:typed_data';

import 'package:bull_ark/ark_wallet_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';

void main() {
  final stamp = WalletRevision(
    key: WalletKey(id: 'selected-source', network: BitcoinNetwork.regtest),
    generation: 3,
    revision: 7,
  );
  const point = (txId: 'public-source-transaction', vout: 0);
  Balances values(int spendable) => Balances(
    confirmedSat: BigInt.from(2000),
    immatureSat: BigInt.zero,
    trustedPendingSat: BigInt.zero,
    untrustedPendingSat: BigInt.zero,
    spendableSat: BigInt.from(spendable),
    totalSat: BigInt.from(2000),
  );
  final coin = BitcoinCoin(
    outpoint: point,
    amountSat: BigInt.from(2000),
    scriptPubkey: Uint8List(0),
    address: null,
    keychain: Keychain.external,
    confirmations: 2,
  );

  Future<Sats?> read({
    int amount = 1234,
    WalletRevisionState? revision,
    bool frozen = false,
    bool load = true,
    SyncFailure? freezeFailure,
    Set<Outpoint> held = const {},
  }) async {
    final wallet = await testWallet(
      key: stamp.key,
      balances: values(amount),
      coins: [coin],
      frozen: frozen ? {point} : const {},
      load: load,
      freezeFailure: freezeFailure,
    );
    final snapshot = wallet.snapshot;
    if (freezeFailure != null) {
      expect(snapshot?.utxos.single.outpoint, point);
      expect(snapshot?.coins, isNull);
    }
    return availableArkSourceBalance(
      snapshot: snapshot,
      stamp: stamp,
      revision:
          revision ??
          WalletRevisionState(stamp: stamp, lifecycle: WalletLifecycle.active),
      reservations: held,
    );
  }

  test(
    'uses the trusted source balance rather than summing all outputs',
    () async {
      expect(await read(), Sats.fromInt(1234));
      expect(await read(amount: 0), Sats.zero);
    },
  );
  test(
    'unpublished, unclassified and negative values remain unknown',
    () async {
      expect(await read(load: false), isNull);
      expect(await read(freezeFailure: const SyncStorageFailure()), isNull);
      expect(await read(amount: -1), isNull);
    },
  );
  test(
    'another revision, ended generation or failed sync remains unknown',
    () async {
      final advanced = WalletRevision(
        key: stamp.key,
        generation: 3,
        revision: 8,
      );
      final other = WalletRevision(key: stamp.key, generation: 4, revision: 7);
      expect(
        await read(
          revision: WalletRevisionState(
            stamp: advanced,
            lifecycle: WalletLifecycle.active,
          ),
        ),
        isNull,
      );
      expect(
        await read(
          revision: WalletRevisionState(
            stamp: other,
            lifecycle: WalletLifecycle.active,
          ),
        ),
        isNull,
      );
      expect(
        await read(
          revision: WalletRevisionState(
            stamp: stamp,
            lifecycle: WalletLifecycle.deleted,
          ),
        ),
        isNull,
      );
      expect(
        await read(
          revision: WalletRevisionState(
            stamp: stamp,
            lifecycle: WalletLifecycle.active,
            syncFailed: true,
          ),
        ),
        isNull,
      );
    },
  );
  test(
    'a frozen or Board-held output comes off the available amount',
    () async {
      // The only coin is protected: nothing is left for a new Board.
      expect(await read(amount: 2000, frozen: true), Sats.zero);
      expect(await read(amount: 2000, held: {point}), Sats.zero);
      // The rest of the wallet stays available.
      expect(await read(amount: 5000, held: {point}), Sats.fromInt(3000));
      expect(
        await read(amount: 5000, frozen: true, held: {point}),
        Sats.fromInt(3000),
      );
      expect(
        await read(held: {(txId: 'unrelated', vout: 1)}),
        Sats.fromInt(1234),
      );
    },
  );
}
