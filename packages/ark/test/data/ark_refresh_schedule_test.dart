import 'dart:io';

import 'package:ark/ark.dart';
import 'package:ark/ark_setup.dart';
import 'package:ark/src/data/bark_ark_client.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import '../support/fake_native.dart';

void main() {
  late Directory temp;
  late FakeOpener native;
  late FakeChild child;
  late BarkArkClient client;
  final account = ArkAccountId(
    parent: Fingerprint('12345678'),
    network: BitcoinNetwork.regtest,
    serverIdentity: 'server',
  );
  final config = ArkAccountConfig(
    id: account,
    arkUrl: Uri.parse('http://localhost:3535'),
    primaryEsploraUrl: Uri.parse('http://localhost:3000'),
  );
  T requireOk<T>(Result<T, ArkWalletFailure> result) {
    if (result case Ok(:final value)) return value;
    fail('Expected success');
  }

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('ark-refresh-schedule-');
    native = FakeOpener();
    child = FakeChild();
    client = BarkArkClient(
      storagePath: temp.path,
      childProvider: child,
      transactionVerifier: FakeVerifier(),
      executionPolicy: FakePolicy(),
      executionMode: ArkExecutionMode.foreground,
      stageBudget: FakeBudget(),
      opener: native,
      claimDelivery: FakeClaimDelivery(native),
      preflight: FakePreflight(),
      clock: () => DateTime.utc(2026, 11, 17),
    );
    requireOk(await client.create(config));
  });
  tearDown(() async {
    await client.close();
    temp.deleteSync(recursive: true);
  });

  test('checks payouts first and schedules refreshes after a clean renewing '
      'pass', () async {
    final stages = <String>[];
    native.afterStage = stages.add;
    final pass = requireOk(await client.synchronize(account, renew: true));
    expect(pass.failedStages, isEmpty);
    expect(stages.first, 'payouts');
    expect(stages.last, 'refresh-schedule');
  });

  test('a pass that may not renew schedules refreshes too', () async {
    final stages = <String>[];
    native.afterStage = stages.add;
    requireOk(await client.synchronize(account, renew: false));
    expect(native.executes, 0);
    expect(stages.last, 'refresh-schedule');
  });

  test('a pass reports the refreshes it has just scheduled', () async {
    native.afterStage = (stage) {
      if (stage == 'refresh-schedule') {
        native.scheduledRefreshes = {FakeOpener.firstId};
      }
    };
    final pass = requireOk(await client.synchronize(account, renew: false));
    for (final snapshot in [
      pass.snapshot,
      requireOk(await client.read(account)),
    ]) {
      expect(
        [
          for (final v in snapshot.vtxos)
            if (v.refreshScheduled) v.id,
        ],
        [FakeOpener.firstId],
      );
    }
  });

  test('a schedule that cannot be read does not fail the pass', () async {
    native.failScheduledRefreshes = true;
    final pass = requireOk(await client.synchronize(account, renew: false));
    expect(pass.failedStages, isEmpty);
    expect(pass.snapshot.stale, isFalse);
    expect(pass.snapshot.vtxos.any((v) => v.refreshScheduled), isFalse);
  });

  group('a payment', () {
    Future<ArkOperation> pay() async {
      final quote = requireOk(
        await client.quote(
          account,
          ArkQuoteRequest.payment(
            destination: ArkPaymentDestination(
              kind: ArkDestinationKind.ark,
              value: 'destination',
            ),
            amount: Sats.fromInt(5000),
          ),
        ),
      );
      return requireOk(
        await client.submit(
          account,
          ArkSubmission.confirmQuote(operationId: 'pay', quoteId: quote.id),
        ),
      );
    }

    test('schedules the refresh of its change', () async {
      final stages = <String>[];
      native.afterStage = stages.add;
      await pay();
      expect(native.executes, 1);
      expect(stages, ['refresh-schedule']);
    });

    test('stands when the schedule cannot be updated', () async {
      native.failingStage = 'refresh-schedule';
      final paid = await pay();
      expect(paid.status, isNot(ArkOperationStatus.outcomeUnknown));
      expect(
        requireOk(await client.read(account)).operations.single.status,
        paid.status,
      );
    });
  });

  test('schedules nothing when the server cannot be reached', () async {
    final stages = <String>[];
    native.afterStage = stages.add;
    native.failingStage = 'server';
    final pass = requireOk(await client.synchronize(account, renew: true));
    expect(pass.failedStages, contains('server'));
    expect(pass.snapshot.stale, isTrue);
    expect(stages, isNot(contains('refresh-schedule')));
  });

  test('a VTXO found gone without a record in the pass that renews the '
      'rest holds back neither the renewal nor the schedule', () async {
    final stages = <String>[];
    native.afterStage = stages.add;
    native.inventoryOverride = [
      ArkVtxo(
        id: FakeOpener.firstId,
        amount: Sats.fromInt(10000),
        expiryHeight: 1100,
        state: ArkVtxoState.spendable,
      ),
    ];
    final pass = requireOk(await client.synchronize(account, renew: true));
    expect(pass.failedStages, isEmpty);
    expect(pass.submittedRounds, isNotEmpty);
    expect(stages.last, 'refresh-schedule');
    expect(
      pass.snapshot.vtxos.singleWhere((v) => v.id == FakeOpener.secondId).state,
      ArkVtxoState.unknown,
    );
  });

  for (final stage in ['ark', 'lightning', 'rounds', 'boards', 'onchain']) {
    test('a failed $stage stage holds back neither the schedule nor the '
        'wallet', () async {
      final stages = <String>[];
      native.afterStage = stages.add;
      native.failingStage = stage;
      final pass = requireOk(await client.synchronize(account, renew: true));
      expect(pass.failedStages, [stage]);
      expect(stages.last, 'refresh-schedule');
      // A pass that starts no renewal: one that does is out of date until the next.
      final plain = requireOk(await client.synchronize(account, renew: false));
      expect(plain.failedStages, [stage]);
      expect(plain.snapshot.stale, isFalse);
      expect(requireOk(await client.read(account)).stale, isFalse);
    });
  }

  test('a failed payout check does not fail the pass', () async {
    native.failingStage = 'payouts';
    final pass = requireOk(await client.synchronize(account, renew: false));
    expect(pass.failedStages, isEmpty);
    expect(pass.failedStageKinds, isEmpty);
    expect(pass.snapshot.stale, isFalse);
  });

  test('co-signer proofs are fetched after the rounds and never fail the '
      'pass', () async {
    final stages = <String>[];
    native.afterStage = stages.add;
    requireOk(await client.synchronize(account, renew: false));
    expect(stages.indexOf('cosigners'), greaterThan(stages.indexOf('rounds')));
    native.failingStage = 'cosigners';
    final pass = requireOk(await client.synchronize(account, renew: false));
    expect(pass.failedStages, isEmpty);
    expect(pass.failedStageKinds, isEmpty);
    expect(pass.snapshot.stale, isFalse);
  });

  test('a failed schedule update does not fail the pass', () async {
    native.failingStage = 'refresh-schedule';
    final pass = requireOk(await client.synchronize(account, renew: true));
    expect(pass.failedStages, isEmpty);
    expect(pass.failedStageKinds, isEmpty);
    expect(pass.submittedRounds, isNotEmpty);
  });

  test('scheduling is asked of the policy like any other lot', () async {
    final stages = <String>[];
    native.afterStage = stages.add;
    // The two renewal lots are admitted first.
    child.refuseBatchAt = 2;
    final pass = requireOk(await client.synchronize(account, renew: true));
    expect(child.batchAdmissions, 3);
    expect(native.executes, 2);
    expect(stages, isNot(contains('refresh-schedule')));
    expect(pass.failedStages, isEmpty);
  });
}
