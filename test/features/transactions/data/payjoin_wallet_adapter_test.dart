import 'dart:async';
import 'dart:typed_data';

import 'package:ark/funding.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:fake_async/fake_async.dart';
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

  for (final recovers in [false, true]) {
    test(
      'spendable UTXO read ${recovers ? 'recovers on' : 'stops after'} the fifth read',
      () async {
        final key = sync.WalletKey(
          id: 'wallet',
          network: BitcoinNetwork.mainnet,
        );
        when(() => metadata.readWallet(key.id)).thenAnswer(
          (_) async => Ok(
            walletRegistrationForTesting(id: key.id, network: key.network),
          ),
        );
        final coin = sync.BitcoinCoin(
          outpoint: (txId: '11' * 32, vout: 0),
          amountSat: BigInt.from(10000),
          scriptPubkey: Uint8List.fromList([0, 20, ...List.filled(20, 1)]),
          address: null,
          keychain: sync.Keychain.external,
          confirmations: 1,
        );
        late FakeAsync time;
        final readTimes = <int>[];
        var contend = false;
        List<PayjoinUtxo>? coins;
        Object? refusal;
        var resolutions = 0;
        fakeAsync((async) {
          time = async;
          late final sync.Wallet handle;
          unawaited(
            testWallet(
              key: key,
              coins: [coin],
              frameFailure: () {
                if (!contend) return null;
                readTimes.add(time.elapsed.inMilliseconds);
                return recovers && readTimes.length == 5
                    ? null
                    : const sync.SyncBusyFailure();
              },
            ).then((value) => handle = value),
          );
          async.flushMicrotasks();
          contend = true;
          final wallet = adapter(
            (_) => sync.BitcoinSpendStatus.ready,
            loadWallet: (requested) async {
              expect(requested, key);
              resolutions++;
              return Ok(handle);
            },
          );
          unawaited(
            wallet
                .spendableUtxos(
                  walletId: key.id,
                  network: BitcoinNetwork.mainnet,
                )
                .then<void>(
                  (value) {
                    coins = value;
                  },
                  onError: (Object error) {
                    refusal = error;
                  },
                ),
          );
          async.elapse(const Duration(seconds: 10));
          expect(readTimes, [0, 250, 750, 1500, 2500]);
          expect(resolutions, 1);
          expect(checks, 1);
          expect(async.pendingTimers, isEmpty);
        });
        if (recovers) {
          expect(refusal, isNull);
          expect(coins?.single.outpoint, coin.outpoint);
        } else {
          expect(coins, isNull);
          expect(
            refusal,
            isA<PayjoinSpendBlockedException>().having(
              (error) => error.busy,
              'busy',
              isTrue,
            ),
          );
        }
        verify(() => metadata.readWallet(key.id)).called(1);
      },
    );
  }

  for (final recovers in [false, true]) {
    test(
      'ownership capture ${recovers ? 'recovers on' : 'stops after'} the fifth read',
      () async {
        final key = sync.WalletKey(
          id: 'wallet',
          network: BitcoinNetwork.mainnet,
        );
        when(() => metadata.readWallet(key.id)).thenAnswer(
          (_) async => Ok(
            walletRegistrationForTesting(id: key.id, network: key.network),
          ),
        );
        final outpoint = (txId: '11' * 32, vout: 0);
        final script = Uint8List.fromList([0, 20, ...List.filled(20, 1)]);
        late FakeAsync time;
        final readTimes = <int>[];
        var contend = false;
        final handle = await testWallet(
          key: key,
          ownedScripts: [script],
          ownedOutpoints: [outpoint],
          frameFailure: () {
            if (!contend) return null;
            readTimes.add(time.elapsed.inMilliseconds);
            return recovers && readTimes.length == 5
                ? null
                : const sync.SyncBusyFailure();
          },
        );
        expect(handle.snapshot?.ownsScript(script), isTrue);
        contend = true;
        var resolutions = 0;
        final wallet = adapter(
          (_) => fail('Ownership does not check spend status'),
          loadWallet: (requested) async {
            expect(requested, key);
            resolutions++;
            return Ok(handle);
          },
        );
        PayjoinWalletOwnership? ownership;
        Object? refusal;
        fakeAsync((async) {
          time = async;
          unawaited(
            wallet
                .captureOwnership(
                  walletId: key.id,
                  network: BitcoinNetwork.mainnet,
                )
                .then<void>(
                  (value) {
                    ownership = value;
                  },
                  onError: (Object error) {
                    refusal = error;
                  },
                ),
          );
          async.elapse(const Duration(seconds: 10));
          expect(readTimes, [0, 250, 750, 1500, 2500]);
          expect(resolutions, 1);
          expect(async.pendingTimers, isEmpty);
        });
        if (recovers) {
          expect(refusal, isNull);
          expect(ownership?.ownsScript(script), isTrue);
          expect(ownership?.ownsOutpoint(outpoint), isTrue);
        } else {
          expect(ownership, isNull);
          expect(handle.snapshot?.ownsScript(script), isTrue);
          expect(
            refusal,
            isA<PayjoinSpendBlockedException>().having(
              (error) => error.busy,
              'busy',
              isTrue,
            ),
          );
        }
        verify(() => metadata.readWallet(key.id)).called(1);
      },
    );
  }
}
