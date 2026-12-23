import 'package:rust_bindings/boltz.dart' show BoltzError, ClaimTx;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/src/domain/entities/pending_claim.dart';
import 'package:test/test.dart';

final _tx = ClaimTx(
  txHex: 'aa',
  txid: 'bb',
  feeSat: BigInt.from(200),
  preimageSent: true,
);

const _claim = PendingClaim(
  txHex: 'aa',
  txid: 'bb',
  feeSat: 200,
  address: 'bc1qclaim',
);

void main() {
  group('claimRecordingSigned', () {
    test('records a signed claim before it is returned', () async {
      final events = <String>[];
      PendingClaim? recorded;

      final result = await claimRecordingSigned(
        claim: () async {
          events.add('claim');
          return _tx;
        },
        address: 'bc1qclaim',
        record: (signed) async {
          recorded = signed;
          events.add('record');
        },
      );
      events.add('returned');

      expect(result, _claim);
      expect(recorded, _claim);
      expect(events, ['claim', 'record', 'returned']);
    });

    test('records the mark alone for a PreimageSent error', () async {
      final recorded = <PendingClaim?>[];
      const error = BoltzError(
        kind: 'PreimageSent',
        message: 'preimage sent',
        causeKind: 'HTTP',
      );

      await expectLater(
        claimRecordingSigned(
          claim: () async => throw error,
          address: 'bc1qclaim',
          record: (signed) async => recorded.add(signed),
        ),
        throwsA(error),
      );
      expect(recorded, [null]);
    });

    test('records nothing for any other error', () async {
      var recorded = 0;
      for (final error in <Object>[
        const BoltzError(kind: 'LockupNotVisible', message: 'not visible'),
        const BoltzError(kind: 'LockupUnderfunded', message: 'underfunded'),
        StateError('native failure'),
      ]) {
        await expectLater(
          claimRecordingSigned(
            claim: () async => throw error,
            address: 'bc1qclaim',
            record: (_) async => recorded++,
          ),
          throwsA(error),
        );
      }
      expect(recorded, 0);
    });

    test('a failed record still returns the signed claim', () async {
      final result = await claimRecordingSigned(
        claim: () async => _tx,
        address: 'bc1qclaim',
        record: (_) async => throw StateError('storage locked'),
      );

      expect(result, _claim);
    });

    test('a failed record still rethrows the PreimageSent error', () async {
      const error = BoltzError(kind: 'PreimageSent', message: 'preimage sent');

      await expectLater(
        claimRecordingSigned(
          claim: () async => throw error,
          address: 'bc1qclaim',
          record: (_) async => throw StateError('storage locked'),
        ),
        throwsA(error),
      );
    });
  });

  group('a pending claim', () {
    test('waits for the user after two refused broadcasts', () {
      expect(_claim.waitsForUser, isFalse);
      expect(_claim.refused().waitsForUser, isFalse);
      expect(_claim.refused().refused().waitsForUser, isTrue);
    });

    test('keeps its transaction when a refusal is counted', () {
      final refused = _claim.refused();

      expect(refused.failedBroadcasts, 1);
      expect(refused.txHex, _claim.txHex);
      expect(refused.txid, _claim.txid);
      expect(refused.feeSat, _claim.feeSat);
      expect(refused.address, _claim.address);
    });
  });
}
