import 'dart:convert';

import 'package:rust_bindings/boltz.dart' show BoltzError, ClaimTx;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:test/test.dart';

ClaimTx _signed({bool preimageSent = true}) => ClaimTx(
  txHex: 'aa',
  txid: 'bb',
  feeSat: BigInt.from(200),
  preimageSent: preimageSent,
);

void main() {
  group('claimRecordingSigned', () {
    test('records a signed claim before it is returned', () async {
      final events = <String>[];
      final claim = _signed();
      ClaimTx? recorded;

      final result = await claimRecordingSigned(
        claim: () async {
          events.add('claim');
          return claim;
        },
        record: (signed) async {
          recorded = signed;
          events.add('record');
        },
      );
      events.add('returned');

      expect(result, claim);
      expect(recorded, claim);
      expect(events, ['claim', 'record', 'returned']);
    });

    test('records the mark alone for a PreimageSent error', () async {
      final recorded = <ClaimTx?>[];
      const error = BoltzError(
        kind: 'PreimageSent',
        message: 'preimage sent',
        causeKind: 'HTTP',
      );

      await expectLater(
        claimRecordingSigned(
          claim: () async => throw error,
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
            record: (_) async => recorded++,
          ),
          throwsA(error),
        );
      }
      expect(recorded, 0);
    });

    test('a failed record still returns the signed claim', () async {
      final claim = _signed();

      final result = await claimRecordingSigned(
        claim: () async => claim,
        record: (_) async => throw StateError('storage locked'),
      );

      expect(result, claim);
    });

    test('a failed record still rethrows the PreimageSent error', () async {
      const error = BoltzError(kind: 'PreimageSent', message: 'preimage sent');

      await expectLater(
        claimRecordingSigned(
          claim: () async => throw error,
          record: (_) async => throw StateError('storage locked'),
        ),
        throwsA(error),
      );
    });
  });

  group('the stored signed claim', () {
    const blob = '{"id":"swap","out_amount":50000}';

    test('is kept with its address and the mark, and nothing else changes', () {
      final stored = blobWithSignedClaim(blob, _signed(), 'bc1qclaim');

      expect(jsonDecode(stored), {
        'id': 'swap',
        'out_amount': 50000,
        'preimage_sent': true,
        'pending_claim': {
          'tx_hex': 'aa',
          'txid': 'bb',
          'fee_sat': 200,
          'address': 'bc1qclaim',
        },
      });
      expect(preimageSentIn(stored), isTrue);
      expect(pendingClaimIn(stored), (
        txHex: 'aa',
        txid: 'bb',
        feeSat: 200,
        address: 'bc1qclaim',
      ));
    });

    test('is dropped without touching the mark', () {
      final dropped = blobWithoutPendingClaim(
        blobWithSignedClaim(blob, _signed(), 'bc1qclaim'),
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
