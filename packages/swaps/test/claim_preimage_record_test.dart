import 'package:rust_bindings/boltz.dart' show BoltzError, ClaimTx;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:test/test.dart';

ClaimTx _signed({required bool preimageSent}) =>
    ClaimTx(txHex: 'aa', feeSat: BigInt.from(200), preimageSent: preimageSent);

void main() {
  test('a signed claim is recorded before it is returned', () async {
    final events = <String>[];
    final claim = _signed(preimageSent: true);

    final result = await claimRecordingPreimageSent(
      claim: () async {
        events.add('claim');
        return claim;
      },
      record: () async => events.add('record'),
    );
    events.add('returned');

    expect(result, claim);
    expect(events, ['claim', 'record', 'returned']);
  });

  test('a PreimageSent error is recorded, then rethrown', () async {
    var recorded = 0;
    const error = BoltzError(
      kind: 'PreimageSent',
      message: 'preimage sent',
      causeKind: 'HTTP',
    );

    await expectLater(
      claimRecordingPreimageSent(
        claim: () async => throw error,
        record: () async => recorded++,
      ),
      throwsA(error),
    );
    expect(recorded, 1);
  });

  test('any other error leaves the stored swap untouched', () async {
    var recorded = 0;
    for (final error in <Object>[
      const BoltzError(kind: 'LockupNotVisible', message: 'not visible'),
      const BoltzError(kind: 'LockupUnderfunded', message: 'underfunded'),
      StateError('native failure'),
    ]) {
      await expectLater(
        claimRecordingPreimageSent(
          claim: () async => throw error,
          record: () async => recorded++,
        ),
        throwsA(error),
      );
    }
    expect(recorded, 0);
  });

  test('a claim without the mark is not recorded', () async {
    var recorded = 0;
    await claimRecordingPreimageSent(
      claim: () async => _signed(preimageSent: false),
      record: () async => recorded++,
    );
    expect(recorded, 0);
  });

  test('a failed record still returns the signed claim', () async {
    final claim = _signed(preimageSent: true);

    final result = await claimRecordingPreimageSent(
      claim: () async => claim,
      record: () async => throw StateError('storage locked'),
    );

    expect(result, claim);
  });

  test('a failed record still rethrows the PreimageSent error', () async {
    const error = BoltzError(kind: 'PreimageSent', message: 'preimage sent');

    await expectLater(
      claimRecordingPreimageSent(
        claim: () async => throw error,
        record: () async => throw StateError('storage locked'),
      ),
      throwsA(error),
    );
  });
}
