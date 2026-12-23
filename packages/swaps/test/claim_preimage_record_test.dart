import 'dart:convert';

import 'package:rust_bindings/boltz.dart' show BoltzError, ClaimTx;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:test/test.dart';

final _tx = ClaimTx(
  txHex: 'aa',
  txid: 'bb',
  feeSat: BigInt.from(200),
  preimageSent: true,
);

const PendingClaim _claim = (
  txHex: 'aa',
  txid: 'bb',
  feeSat: 200,
  address: 'bc1qclaim',
  failedBroadcasts: 0,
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

  group('the stored signed claim', () {
    const blob = '{"id":"swap","out_amount":50000}';

    test('is kept whole with the mark, and nothing else changes', () {
      final stored = blobWithPendingClaim(blob, _claim);

      expect(jsonDecode(stored), {
        'id': 'swap',
        'out_amount': 50000,
        'preimage_sent': true,
        'pending_claim': {
          'tx_hex': 'aa',
          'txid': 'bb',
          'fee_sat': 200,
          'address': 'bc1qclaim',
          'failed_broadcasts': 0,
        },
      });
      expect(preimageSentIn(stored), isTrue);
      expect(pendingClaimIn(stored), _claim);
    });

    test('counts its failed broadcasts', () {
      final once = blobWithFailedBroadcast(blobWithPendingClaim(blob, _claim));
      final twice = blobWithFailedBroadcast(once);

      expect(pendingClaimIn(once)?.failedBroadcasts, 1);
      expect(pendingClaimIn(twice)?.failedBroadcasts, 2);
      expect(pendingClaimIn(twice)?.txid, 'bb');
      expect(blobWithFailedBroadcast(blob), blob);
    });

    test('reads a count it does not hold as none', () {
      const stored =
          '{"pending_claim":{"tx_hex":"aa","txid":"bb","fee_sat":200,'
          '"address":"bc1qclaim"}}';

      expect(pendingClaimIn(stored), _claim);
    });

    test('is dropped without touching the mark', () {
      final dropped = blobWithoutPendingClaim(
        blobWithPendingClaim(blob, _claim),
      );

      expect(pendingClaimIn(dropped), isNull);
      expect(preimageSentIn(dropped), isTrue);
    });

    test('reads as absent from a blob without one or an unreadable one', () {
      expect(pendingClaimIn(null), isNull);
      expect(pendingClaimIn(blob), isNull);
      expect(pendingClaimIn('not json'), isNull);
      expect(
        pendingClaimIn('{"pending_claim":{"tx_hex":"aa","txid":"bb"}}'),
        isNull,
      );
    });
  });
}
