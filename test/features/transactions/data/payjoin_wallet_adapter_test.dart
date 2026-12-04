import 'dart:typed_data';

import 'package:ark/funding.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart'
    show unlockedSessionAuthority, walletRegistrationForTesting;
import 'package:sync/sync.dart' as sync;
import 'package:sync/testing.dart' show testWallet;
import 'package:transactions/testing.dart';

class _Metadata extends Mock implements WalletInventory {}

void main() {
  late _Metadata metadata;
  late int checks;

  PayjoinWalletAdapter adapter(
    sync.BitcoinSpendStatus Function(int) status, {
    Future<Result<sync.Wallet, sync.SyncFailure>> Function(sync.WalletKey)?
    loadWallet,
  }) => PayjoinWalletAdapter(
    Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => '/tmp',
    ),
    loadWallet ?? (_) async => throw StateError('no wallet handle expected'),
    (_) async => status(++checks),
    metadata,
    const ArkFundingSigningGuard(authority: null),
  );

  Future<void> utxos(PayjoinWalletAdapter adapter) => adapter.spendableUtxos(
    walletId: 'wallet',
    network: BitcoinNetwork.mainnet,
  );

  setUp(() {
    checks = 0;
    metadata = _Metadata();
    when(
      () => metadata.readWallet(any()),
    ).thenAnswer((_) async => const Err(WalletRegistrationNotFoundFailure()));
  });

  test('brief contention does not pause a proposal', () async {
    final wallet = adapter(
      (check) => check < 3
          ? sync.BitcoinSpendStatus.busy
          : sync.BitcoinSpendStatus.ready,
    );
    // Admitted: the adapter went on to read the wallet.
    await expectLater(utxos(wallet), throwsStateError);
    expect(checks, 3);
    verify(() => metadata.readWallet('wallet')).called(1);
  });

  test('lasting contention pauses after a bounded wait', () async {
    final wallet = adapter((_) => sync.BitcoinSpendStatus.busy);
    await expectLater(
      utxos(wallet),
      throwsA(
        isA<PayjoinSpendBlockedException>().having(
          (e) => e.busy,
          'busy',
          isTrue,
        ),
      ),
    );
    expect(checks, 5);
    verifyNever(() => metadata.readWallet(any()));
  });

  test('an unobserved payment pauses without retrying', () async {
    final wallet = adapter((_) => sync.BitcoinSpendStatus.pending);
    await expectLater(
      utxos(wallet),
      throwsA(
        isA<PayjoinSpendBlockedException>().having(
          (e) => e.busy,
          'busy',
          isFalse,
        ),
      ),
    );
    expect(checks, 1);
  });

  test(
    'a busy wallet resolution after admission stays a typed refusal',
    () async {
      const network = BitcoinNetwork.mainnet;
      final key = sync.WalletKey(id: 'wallet', network: network);
      final registration = walletRegistrationForTesting(
        id: key.id,
        network: network,
      );
      when(() => metadata.readWallet(key.id))
          .thenAnswer((_) async => Ok(registration));
      final coin = sync.BitcoinCoin(
        outpoint: (txId: '11' * 32, vout: 0),
        amountSat: BigInt.from(10000),
        scriptPubkey: Uint8List.fromList([0, 20, ...List.filled(20, 1)]),
        address: null,
        keychain: sync.Keychain.external,
        confirmations: 1,
      );
      final handle = await testWallet(key: key, coins: [coin]);
      var resolutions = 0;
      final wallet = adapter(
        (_) => sync.BitcoinSpendStatus.ready,
        loadWallet: (requested) async {
          expect(requested, key);
          return ++resolutions == 1
              ? const Err(sync.SyncBusyFailure())
              : Ok(handle);
        },
      );

      await expectLater(
        utxos(wallet),
        throwsA(
          isA<PayjoinSpendBlockedException>().having(
            (e) => e.busy,
            'busy',
            isTrue,
          ),
        ),
      );
      expect(resolutions, 1);
      expect(checks, 1);

      // The adapter exposes the refusal; the caller, not the adapter, retries.
      final coins = await wallet.spendableUtxos(
        walletId: key.id,
        network: network,
      );
      expect(coins.single.outpoint, coin.outpoint);
      expect(resolutions, 2);
      expect(checks, 2);
    },
  );

  test('a resolved wallet with busy exact coin reads does not cause adapter retries', () async {
    final key = sync.WalletKey(id: 'wallet', network: BitcoinNetwork.mainnet);
    when(() => metadata.readWallet(key.id)).thenAnswer(
      (_) async =>
          Ok(walletRegistrationForTesting(id: key.id, network: key.network)),
    );
    var busy = false;
    var reads = 0;
    final handle = await testWallet(
      key: key,
      frameFailure: () {
        if (!busy) return null;
        reads++;
        return const sync.SyncBusyFailure();
      },
    );
    var resolutions = 0;
    final wallet = adapter(
      (_) => sync.BitcoinSpendStatus.ready,
      loadWallet: (requested) async {
        expect(requested, key);
        resolutions++;
        busy = true;
        return Ok(handle);
      },
    );

    await expectLater(
      utxos(wallet),
      throwsA(
        isA<PayjoinSpendBlockedException>().having(
          (error) => error.busy,
          'busy',
          isTrue,
        ),
      ),
    );
    expect(reads, 5);
    expect(resolutions, 1);
    expect(checks, 1);
    verify(() => metadata.readWallet(key.id)).called(1);
  });
}
