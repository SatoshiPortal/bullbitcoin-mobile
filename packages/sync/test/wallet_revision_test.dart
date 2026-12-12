import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/src/domain/wallet_revision.dart'
    show
        internalWalletLifecycleGeneration,
        internalWalletLifecycleToken,
        internalWalletRevision,
        internalWalletRevisionNumbers;
import 'package:sync/protocol.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';

void main() {
  final keyA = WalletKey(id: 'wallet-a', network: BitcoinNetwork.testnet);
  final keyASameIdLiquid = WalletKey(
    id: 'wallet-a',
    network: LiquidNetwork.testnet,
  );
  final keyB = WalletKey(id: 'wallet-b', network: BitcoinNetwork.testnet);

  group('WalletRevision opaque contract', () {
    test(
      'equality and hashCode depend on key, network, generation, revision',
      () {
        final r1 = internalWalletRevision(
          key: keyA,
          generation: 1,
          revision: 2,
        );
        final r1Copy = internalWalletRevision(
          key: keyA,
          generation: 1,
          revision: 2,
        );
        final r2 = internalWalletRevision(
          key: keyA,
          generation: 1,
          revision: 3,
        );
        final g2 = internalWalletRevision(
          key: keyA,
          generation: 2,
          revision: 2,
        );
        final otherNet = internalWalletRevision(
          key: keyASameIdLiquid,
          generation: 1,
          revision: 2,
        );
        final otherKey = internalWalletRevision(
          key: keyB,
          generation: 1,
          revision: 2,
        );

        expect(r1, equals(r1Copy));
        expect(r1.hashCode, equals(r1Copy.hashCode));
        expect(r1, isNot(equals(r2)));
        expect(r1, isNot(equals(g2)));
        expect(r1, isNot(equals(otherNet)));
        expect(r1, isNot(equals(otherKey)));
        expect(r1.diagnosticLabel, '1:2');
        expect(r1.toString(), contains('1:2'));
        expect(internalWalletRevisionNumbers(r1), (generation: 1, revision: 2));
        expect(internalWalletLifecycleGeneration(r1.lifecycle), 1);
        final token = internalWalletLifecycleToken(key: keyA, generation: 1);
        expect(token, equals(r1.lifecycle));
        expect(
          () => internalWalletLifecycleToken(key: keyA, generation: -1),
          throwsArgumentError,
        );
      },
    );

    test('sameLifecycle checks key and internal incarnation only', () {
      final gen1Rev0 = internalWalletRevision(
        key: keyA,
        generation: 1,
        revision: 0,
      );
      final gen1Rev5 = internalWalletRevision(
        key: keyA,
        generation: 1,
        revision: 5,
      );
      final gen2Rev0 = internalWalletRevision(
        key: keyA,
        generation: 2,
        revision: 0,
      );
      final otherNet = internalWalletRevision(
        key: keyASameIdLiquid,
        generation: 1,
        revision: 0,
      );
      final otherKey = internalWalletRevision(
        key: keyB,
        generation: 1,
        revision: 0,
      );

      expect(gen1Rev0.sameLifecycle(gen1Rev5), isTrue);
      expect(gen1Rev5.sameLifecycle(gen1Rev0), isTrue);
      expect(gen1Rev0.sameLifecycle(gen2Rev0), isFalse);
      expect(gen1Rev0.sameLifecycle(otherNet), isFalse);
      expect(gen1Rev0.sameLifecycle(otherKey), isFalse);
      expect(gen1Rev0.lifecycle, equals(gen1Rev5.lifecycle));
      expect(gen1Rev0.lifecycle.hashCode, equals(gen1Rev5.lifecycle.hashCode));
      expect(gen1Rev0.lifecycle, isNot(equals(gen2Rev0.lifecycle)));
      expect(gen1Rev0.lifecycle, isNot(equals(otherNet.lifecycle)));
    });

    test('isAtOrAfter enforces sameLifecycle and sequence ordering', () {
      final gen1Rev1 = internalWalletRevision(
        key: keyA,
        generation: 1,
        revision: 1,
      );
      final gen1Rev3 = internalWalletRevision(
        key: keyA,
        generation: 1,
        revision: 3,
      );
      final gen2Rev9 = internalWalletRevision(
        key: keyA,
        generation: 2,
        revision: 9,
      );
      final otherKeyRev0 = internalWalletRevision(
        key: keyB,
        generation: 1,
        revision: 0,
      );

      expect(gen1Rev1.isAtOrAfter(gen1Rev1), isTrue);
      expect(gen1Rev3.isAtOrAfter(gen1Rev1), isTrue);
      expect(gen1Rev1.isAtOrAfter(gen1Rev3), isFalse);
      expect(gen2Rev9.isAtOrAfter(gen1Rev1), isFalse);
      expect(gen1Rev3.isAtOrAfter(gen2Rev9), isFalse);
      expect(gen1Rev3.isAtOrAfter(otherKeyRev0), isFalse);
    });
  });

  group('WalletRevisionStorageV1', () {
    test('round-trips WalletRevision, WalletLifecycleToken, and token', () {
      final rev = internalWalletRevision(
        key: keyA,
        generation: 4,
        revision: 17,
      );
      final encoded = WalletRevisionStorageV1.encode(rev);
      expect(encoded, (generation: 4, revision: 17));
      expect(
        WalletRevisionStorageV1.decode(
          key: keyA,
          generation: encoded.generation,
          revision: encoded.revision,
        ),
        rev,
      );
      expect(WalletRevisionStorageV1.token(rev), '4:17');

      final lifecycleInt = WalletRevisionStorageV1.encodeLifecycle(
        rev.lifecycle,
      );
      expect(lifecycleInt, 4);
      expect(
        WalletRevisionStorageV1.decodeLifecycle(
          key: keyA,
          generation: lifecycleInt,
        ),
        rev.lifecycle,
      );
    });

    test('rejects negative bounds', () {
      expect(
        () => WalletRevisionStorageV1.decode(
          key: keyA,
          generation: -1,
          revision: 0,
        ),
        throwsArgumentError,
      );
      expect(
        () => WalletRevisionStorageV1.decode(
          key: keyA,
          generation: 0,
          revision: -1,
        ),
        throwsArgumentError,
      );
      expect(
        () =>
            WalletRevisionStorageV1.decodeLifecycle(key: keyA, generation: -1),
        throwsArgumentError,
      );
    });
  });
}
