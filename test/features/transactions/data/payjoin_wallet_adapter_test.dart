import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ark/funding.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart'
    show
        FakeSecureStoragePlatform,
        unlockedSessionAuthority,
        walletRegistrationForTesting;
import 'package:sync/sync.dart' as sync;
import 'package:sync/testing.dart' show testRevision, testWallet;
import 'package:transactions/testing.dart';

class _Metadata extends Mock implements WalletInventory {}

void main() {
  late _Metadata metadata;

  PayjoinWalletAdapter adapter({
    Future<Result<sync.Wallet, sync.SyncFailure>> Function(sync.WalletKey)?
    loadWallet,
    Future<
      Result<
        ({sync.WalletRevision revision, sync.OwnershipIndex ownership}),
        sync.SyncFailure
      >
    >
    Function(sync.WalletKey)?
    captureOwnership,
    Future<Result<String, sync.SyncFailure>> Function(
      sync.WalletKey,
      String, {
      required sync.WalletRevision expectedLifecycle,
      bool Function()? catalogueIsCurrent,
    })?
    annotatePayjoin,
  }) => PayjoinWalletAdapter(
    Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => '/tmp',
    ),
    loadWallet ?? (_) async => throw StateError('no wallet handle expected'),
    metadata,
    const ArkFundingSigningGuard(authority: null),
    const UnrestrictedSigningPolicy(),
    captureOwnership:
        captureOwnership ??
        (_) async => throw StateError('no ownership capture expected'),
    annotatePayjoin:
        annotatePayjoin ??
        (_, _, {required expectedLifecycle, catalogueIsCurrent}) async =>
            throw StateError('no payjoin annotation expected'),
  );

  Future<void> utxos(PayjoinWalletAdapter adapter) => adapter.spendableUtxos(
    walletId: 'wallet',
    network: BitcoinNetwork.mainnet,
  );

  setUp(() {
    metadata = _Metadata();
    when(
      () => metadata.readWallet(any()),
    ).thenAnswer((_) async => const Err(WalletRegistrationNotFoundFailure()));
  });

  test('a busy wallet resolution stays a typed refusal', () async {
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

    // The adapter exposes the refusal; the caller, not the adapter, retries.
    final candidates = await wallet.spendableUtxos(
      walletId: key.id,
      network: network,
    );
    expect(candidates.coins.single.outpoint, coin.outpoint);
    expect(resolutions, 2);
  });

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
                    coins = value.coins;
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
        final revision = testRevision(key: key);
        final expectedOwnership = sync.OwnershipIndex(
          revision: revision,
          scripts: [script],
          outpoints: [outpoint],
        );
        var captures = 0;
        final wallet = adapter(
          captureOwnership: (requested) async {
            expect(requested, key);
            captures++;
            readTimes.add(time.elapsed.inMilliseconds);
            return recovers && readTimes.length == 5
                ? Ok((revision: revision, ownership: expectedOwnership))
                : const Err(sync.SyncBusyFailure());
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
          expect(captures, 5);
          expect(async.pendingTimers, isEmpty);
        });
        if (recovers) {
          expect(refusal, isNull);
          expect(ownership?.ownsScript(script), isTrue);
          expect(ownership?.ownsOutpoint(outpoint), isTrue);
        } else {
          expect(ownership, isNull);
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

  test(
    'captureOwnership throws an Exception (not Error) on SyncStorageFailure',
    () async {
      const network = BitcoinNetwork.mainnet;
      final key = sync.WalletKey(id: 'wallet', network: network);
      when(() => metadata.readWallet(key.id)).thenAnswer(
        (_) async =>
            Ok(walletRegistrationForTesting(id: key.id, network: network)),
      );
      final wallet = adapter(
        captureOwnership: (_) async => const Err(sync.SyncStorageFailure()),
      );

      await expectLater(
        wallet.captureOwnership(walletId: key.id, network: network),
        throwsA(
          isA<Exception>()
              .having((e) => e, 'not Error', isNot(isA<Error>()))
              .having((e) => e.toString(), 'toString', contains('storage')),
        ),
      );
    },
  );

  test(
    'signPsbt throws an Exception (not Error) on SyncStorageFailure',
    () async {
      FakeSecureStoragePlatform(
        entries: {
          'seed_73c5da0a': jsonEncode({
            'mnemonicWords': [...List.filled(11, 'abandon'), 'about'],
            'passphrase': null,
            'runtimeType': 'mnemonic',
          }),
        },
      ).install();
      const network = BitcoinNetwork.mainnet;
      final key = sync.WalletKey(id: 'wallet', network: network);
      when(() => metadata.readWallet(key.id)).thenAnswer(
        (_) async => Ok(
          walletRegistrationForTesting(
            id: key.id,
            network: network,
            signer: WalletSigner.local,
            secretFingerprint: Fingerprint('73c5da0a'),
          ),
        ),
      );
      final revision = testRevision(key: key);
      final ownership = sync.OwnershipIndex(
        revision: revision,
        scripts: const [],
        outpoints: const [],
      );
      final wallet = adapter(
        loadWallet: (_) async => const Err(sync.SyncStorageFailure()),
        captureOwnership: (_) async =>
            Ok((revision: revision, ownership: ownership)),
        annotatePayjoin: (
          _,
          _, {
          required expectedLifecycle,
          catalogueIsCurrent,
        }) async => const Err(sync.SyncStorageFailure()),
      );

      await expectLater(
        wallet.signPsbt(
          walletId: key.id,
          network: network,
          psbt: 'unsigned-psbt',
        ),
        throwsA(
          isA<Exception>()
              .having((e) => e, 'not Error', isNot(isA<Error>()))
              .having((e) => e.toString(), 'toString', contains('storage')),
        ),
      );

      final captured = await wallet.captureOwnership(
        walletId: key.id,
        network: network,
      );
      await expectLater(
        wallet.signPsbt(
          walletId: key.id,
          network: network,
          psbt: 'unsigned-psbt',
          witness: captured.witness,
        ),
        throwsA(
          isA<Exception>()
              .having((e) => e, 'not Error', isNot(isA<Error>()))
              .having((e) => e.toString(), 'toString', contains('storage')),
        ),
      );
    },
  );
}
