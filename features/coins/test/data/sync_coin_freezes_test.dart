import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:labels/labels.dart';
import 'package:coins/coins.dart';
import 'package:coins/src/data/wallet_utxo_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show WalletInventory;
import 'package:secrets/testing.dart';
import 'package:sync/setup.dart' show FreezeStorePort;
import 'package:sync/sync.dart' as sync;
import 'package:sync/testing.dart';

class _Labels extends Mock implements Labels {}

class _Inventory extends Mock implements WalletInventory {}

class _FreezeStore implements FreezeStorePort {
  final _store = MemoryFreezeStore();
  final bool failReadback;
  bool _committed = false;

  _FreezeStore({required this.failReadback});

  @override
  Future<Result<List<sync.FrozenOutpoint>, sync.SyncFailure>> readAll() =>
      _committed && failReadback
      ? Future.value(const Err(sync.SyncStorageFailure()))
      : _store.readAll();

  @override
  Future<Result<void, sync.SyncFailure>> freeze(
    List<sync.FrozenOutpoint> rows,
  ) async {
    final result = await _store.freeze(rows);
    _committed = result is Ok;
    return result;
  }

  @override
  Future<Result<void, sync.SyncFailure>> unfreeze(List<Outpoint> outpoints) =>
      _store.unfreeze(outpoints);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const walletId = 'wpkh([73c5da0a/84h/1h/0h])';
  final key = sync.WalletKey(id: walletId, network: BitcoinNetwork.testnet);
  final kept = (txId: 'a' * 64, vout: 0);
  final frozen = (txId: 'b' * 64, vout: 1);

  late Directory dir;
  late sync.Sync owner;
  late _Labels labels;

  sync.BitcoinCoin coin(Outpoint outpoint) => sync.BitcoinCoin(
    outpoint: outpoint,
    amountSat: BigInt.from(1000),
    scriptPubkey: Uint8List.fromList([0]),
    address: 'tb1q',
    keychain: sync.Keychain.external,
    confirmations: 1,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('coin-freezes-');
    owner = freezesOnlySync(dir.path);
    labels = _Labels();
    when(() => labels.fetch(reference: any(named: 'reference')))
        .thenAnswer((_) async => Ok([]));
  });
  tearDown(() async {
    await owner.close();
    dir.deleteSync(recursive: true);
  });

  WalletUtxoRepositoryImpl repository(
    sync.Wallet wallet, {
    Future<Result<Set<Outpoint>, sync.SyncFailure>> Function()?
    labelFrozenOutpoints,
  }) {
    final inventory = _Inventory();
    when(() => inventory.readWallet(walletId)).thenAnswer(
      (_) async => Ok(
        walletRegistrationForTesting(
          id: walletId,
          network: BitcoinNetwork.testnet,
        ),
      ),
    );
    return WalletUtxoRepositoryImpl(
      inventory: inventory,
      labelsFacade: labels,
      loadWallet: (resolved) async {
        expect(resolved, key);
        return Ok(wallet);
      },
      labelFrozenOutpoints:
          labelFrozenOutpoints ??
          () async => (await owner.coins.attributions()).map(
            (rows) => {for (final row in rows) row.outpoint},
          ),
      freezeWalletOutpoints: (resolved, _) async {
        expect(resolved, key);
        return const Ok(null);
      },
      unfreezeOutpoints: (outpoints) async {
        for (final outpoint in outpoints) {
          if (await owner.coins.unfreeze(outpoint) case Err(:final failure)) {
            return Err(failure);
          }
        }
        return const Ok(null);
      },
    );
  }

  test('coins carry the frozen state sync publishes', () async {
    final wallet = await testWallet(
      key: key,
      coins: [coin(kept), coin(frozen)],
      frozen: {frozen},
    );

    final result = await repository(wallet).getWalletUtxos(walletId: walletId);
    final utxos = (result as Ok<List<WalletUtxo>, CoinsFailure>).value;

    expect(
      {for (final u in utxos) u.outpoint: u.isFrozen},
      {kept: false, frozen: true},
    );
  });

  for (final (store, expected) in [
    ('unreadable', isA<CoinsLoadFailure>()),
    ('readable', isA<CoinsBusyFailure>()),
  ]) {
    test('unknown Labels cannot present a raw UTXO as unfrozen, and a '
        '$store freeze store reads as ${store == 'readable' ? 'busy' : 'a '
                  'load failure'}', () async {
      final wallet = await testWallet(
        key: key,
        coins: [coin(kept)],
        freezeFailure: const sync.SyncStorageFailure(),
      );
      expect(wallet.snapshot?.outpoints.single, kept);
      expect(wallet.snapshot?.coins, isNull);
      final result = await repository(
        wallet,
        labelFrozenOutpoints: () async => store == 'readable'
            ? const Ok({})
            : const Err(sync.SyncStorageFailure()),
      ).getWalletUtxos(walletId: walletId);
      expect(
        result,
        isA<Err<List<WalletUtxo>, CoinsFailure>>().having(
          (err) => err.failure,
          'failure',
          expected,
        ),
      );
      verifyNever(() => labels.fetch(reference: any(named: 'reference')));
    });
  }

  for (final mode in ['unchanged', 'withdrawn', 'replaced']) {
    test('Labels enrichment with a $mode coin partition', () async {
      final wallet = await testWallet(
        key: key,
        coins: [coin(kept)],
        freezeStore: _FreezeStore(failReadback: mode == 'withdrawn'),
      );
      final before = wallet.snapshot;
      expect(before?.coins?.all.single.frozen, isFalse);
      final started = Completer<void>();
      final resume = Completer<void>();
      when(() => labels.fetch(reference: '${kept.txId}:${kept.vout}'))
          .thenAnswer((_) async {
            started.complete();
            await resume.future;
            return Ok([]);
          });
      final pending = repository(wallet).getWalletUtxos(walletId: walletId);
      await started.future;
      try {
        if (mode != 'unchanged') {
          expect(await wallet.coins.freeze(kept), isA<Ok>());
          if (mode == 'replaced') {
            await wallet.snapshots.firstWhere(
              (snapshot) => snapshot?.coins?.all.single.frozen ?? false,
            );
          }
          expect(wallet.snapshot?.outpoints, before?.outpoints);
          expect(wallet.snapshot?.coins, isNot(same(before?.coins)));
          if (mode == 'withdrawn') {
            expect(wallet.snapshot?.coins, isNull);
          } else {
            expect(wallet.snapshot?.coins?.all.single.frozen, isTrue);
          }
        } else {
          expect(wallet.snapshot?.coins, same(before?.coins));
        }
      } finally {
        resume.complete();
      }
      final result = await pending;
      if (mode == 'unchanged') {
        expect(
          result,
          isA<Ok<List<WalletUtxo>, CoinsFailure>>().having(
            (ok) => ok.value.single.outpoint,
            'outpoint',
            kept,
          ),
        );
      } else {
        expect(
          result,
          isA<Err<List<WalletUtxo>, CoinsFailure>>().having(
            (err) => err.failure,
            'failure',
            isA<CoinsBusyFailure>(),
          ),
        );
      }
    });
  }

  test('unfreeze lifts a freeze attributed to another origin', () async {
    expect(await owner.coins.freeze(frozen, origin: ''), isA<Ok>());
    expect(
      await owner.coins.freeze(frozen, origin: 'tr([73c5da0a/86h/1h/0h])'),
      isA<Ok>(),
    );
    final wallet = await testWallet(key: key);

    expect(
      await repository(wallet)
          .unfreezeUtxos(walletId: 'another wallet', outpoints: [frozen]),
      isA<Ok>(),
    );
    final result = await repository(wallet).getAllFrozenOutpoints();
    expect((result as Ok<List<Outpoint>, CoinsFailure>).value, isEmpty);
  });

  test(
    'freeze forwards the exact inventory key and ordered outpoints',
    () async {
      final inventory = _Inventory();
      when(() => inventory.readWallet(walletId)).thenAnswer(
        (_) async => Ok(
          walletRegistrationForTesting(
            id: walletId,
            network: BitcoinNetwork.testnet,
          ),
        ),
      );
      final calls = <({sync.WalletKey key, List<Outpoint> outpoints})>[];
      final repository = WalletUtxoRepositoryImpl(
        inventory: inventory,
        labelsFacade: labels,
        loadWallet: (_) async => fail('Freeze must not load the native wallet'),
        labelFrozenOutpoints: () => fail('Unexpected read'),
        freezeWalletOutpoints: (key, outpoints) async {
          calls.add((key: key, outpoints: outpoints));
          return const Ok(null);
        },
        unfreezeOutpoints: (_) => fail('Unexpected unfreeze'),
      );
      expect(
        await repository.freezeUtxos(
          walletId: walletId,
          outpoints: [kept, frozen],
        ),
        isA<Ok>(),
      );
      expect(calls, hasLength(1));
      expect(calls.single.key, key);
      expect(calls.single.outpoints, [kept, frozen]);
    },
  );

  test('an unreadable freeze store fails; it is never empty', () async {
    final broken = freezesOnlySync(
      '${dir.path}/broken',
      freezes: MemoryFreezeStore()..failure = const sync.SyncStorageFailure(),
    );
    addTearDown(broken.close);
    final repository = WalletUtxoRepositoryImpl(
      inventory: _Inventory(),
      labelsFacade: labels,
      loadWallet: (_) async => fail('unexpected wallet load'),
      labelFrozenOutpoints: () async => (await broken.coins.attributions()).map(
        (rows) => {for (final row in rows) row.outpoint},
      ),
      freezeWalletOutpoints: (_, _) => fail('Unexpected freeze'),
      unfreezeOutpoints: (_) => fail('Unexpected unfreeze'),
    );
    expect(
      await repository.getAllFrozenOutpoints(),
      isA<Err<List<Outpoint>, CoinsFailure>>().having(
        (e) => e.failure,
        'failure',
        isA<CoinsLoadFailure>(),
      ),
    );
  });

  group('a wallet read that finds the wallet mid-update', () {
    WalletUtxoRepositoryImpl failingLoad(sync.SyncFailure failure) {
      final inventory = _Inventory();
      when(() => inventory.readWallet(walletId)).thenAnswer(
        (_) async => Ok(
          walletRegistrationForTesting(
            id: walletId,
            network: BitcoinNetwork.testnet,
          ),
        ),
      );
      return WalletUtxoRepositoryImpl(
        inventory: inventory,
        labelsFacade: labels,
        loadWallet: (_) async => Err(failure),
        labelFrozenOutpoints: () async => fail('unexpected freeze read'),
        freezeWalletOutpoints: (_, _) async => fail('unexpected freeze'),
        unfreezeOutpoints: (_) async => fail('unexpected unfreeze'),
      );
    }

    test('is reported as busy', () async {
      final result = await failingLoad(const sync.SyncBusyFailure())
          .getWalletUtxos(walletId: walletId);

      expect(
        result,
        isA<Err<List<WalletUtxo>, CoinsFailure>>().having(
          (err) => err.failure,
          'failure',
          isA<CoinsBusyFailure>(),
        ),
      );
    });

    test('any other read failure stays a load failure', () async {
      final result = await failingLoad(const sync.SyncStorageFailure())
          .getWalletUtxos(walletId: walletId);

      expect(
        result,
        isA<Err<List<WalletUtxo>, CoinsFailure>>().having(
          (err) => err.failure,
          'failure',
          isA<CoinsLoadFailure>(),
        ),
      );
    });
  });
}
