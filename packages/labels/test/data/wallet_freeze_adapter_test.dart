import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labels/src/data/wallet_freeze_adapter.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart' as sync;
import 'package:sync/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const walletId = 'wpkh([73c5da0a/84h/1h/0h])';
  final key = sync.WalletKey(id: walletId, network: BitcoinNetwork.testnet);
  final kept = (txId: 'a' * 64, vout: 0);
  final frozen = (txId: 'b' * 64, vout: 1);

  late Directory dir;
  late sync.Sync owner;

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
  });
  tearDown(() async {
    await owner.close();
    dir.deleteSync(recursive: true);
  });

  group('BIP329 adapter', () {
    for (final unknown in [false, true]) {
      test('reads raw outpoints with unknown Labels: $unknown', () async {
        final wallet = await testWallet(
          key: key,
          coins: [coin(kept), coin(frozen)],
          frozen: {frozen},
          freezeFailure: unknown ? const sync.SyncStorageFailure() : null,
          ownedOutpoints: [(txId: 'spent', vout: 0)],
        );
        final adapter = WalletFreezeAdapter(
          readInSession: (read) async => Ok(await read()),
          listAttributedFreezes: () => fail('Unexpected freeze read'),
          freezeAttributedOutpoints: (_) => fail('Unexpected freeze'),
          openWallet: (id) async {
            expect(id, walletId);
            return Ok(wallet);
          },
        );

        expect(wallet.snapshot, isNotNull);
        expect(wallet.snapshot?.coins == null, unknown);
        expect(await adapter.getOwnedOutpoints(walletId: walletId), [
          kept,
          frozen,
        ]);
      });
    }

    test('does not report an absent wallet as an empty coin list', () async {
      const failure = sync.SyncNotFoundFailure();
      final adapter = WalletFreezeAdapter(
        readInSession: (read) async => Ok(await read()),
        listAttributedFreezes: () => fail('Unexpected freeze read'),
        freezeAttributedOutpoints: (_) => fail('Unexpected freeze'),
        openWallet: (_) async => const Err(failure),
      );

      await expectLater(
        adapter.getOwnedOutpoints(walletId: walletId),
        throwsA(
          isA<WalletFreezeSyncException>().having(
            (error) => error.failure,
            'failure',
            same(failure),
          ),
        ),
      );
    });

    test(
      'returns an empty list when the loaded wallet holds no coins',
      () async {
        final wallet = await testWallet(key: key);
        final adapter = WalletFreezeAdapter(
          listAttributedFreezes: () => fail('Unexpected freeze read'),
          freezeAttributedOutpoints: (_) => fail('Unexpected freeze'),
          openWallet: (_) async => Ok(wallet),
          readInSession: (read) async => Ok(await read()),
        );

        expect(await adapter.getOwnedOutpoints(walletId: walletId), isEmpty);
      },
    );

    test(
      'refuses a cold handle instead of loading it or returning empty',
      () async {
        final wallet = await testWallet(
          key: key,
          load: false,
          beforeFirstFrame: () => fail('Labels must not hydrate the handle'),
        );
        final adapter = WalletFreezeAdapter(
          readInSession: (read) async => Ok(await read()),
          listAttributedFreezes: () => fail('Unexpected freeze read'),
          freezeAttributedOutpoints: (_) => fail('Unexpected freeze'),
          openWallet: (_) async => Ok(wallet),
        );
        await expectLater(
          adapter.getOwnedOutpoints(walletId: walletId),
          throwsA(
            isA<WalletFreezeSyncException>().having(
              (error) => error.failure,
              'failure',
              isA<sync.SyncBusyFailure>(),
            ),
          ),
        );
        expect(wallet.snapshot, isNull);
      },
    );

    test('keeps every origin, empty ones included', () async {
      final adapter = WalletFreezeAdapter(
        readInSession: (_) =>
            throw StateError('Freeze needs no ownership read'),
        listAttributedFreezes: owner.coins.attributions,
        freezeAttributedOutpoints: (rows) async {
          for (final row in rows) {
            if (await owner.coins.freeze(row.outpoint, origin: row.origin)
                case Err(:final failure)) {
              return Err(failure);
            }
          }
          return const Ok(null);
        },
        openWallet: (_) => throw StateError('Freeze does not load a wallet'),
      );
      await adapter.freeze([
        (walletId: walletId, txId: kept.txId, vout: kept.vout),
        (walletId: null, txId: frozen.txId, vout: frozen.vout),
      ]);

      expect((await adapter.getAllFrozen()).toSet(), {
        (walletId: walletId, txId: kept.txId, vout: kept.vout),
        (walletId: '', txId: frozen.txId, vout: frozen.vout),
      });
    });
  });
}
