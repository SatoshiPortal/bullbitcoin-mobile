import 'dart:io';

import 'package:ark/ark.dart';
import 'package:ark/src/data/bark_ark_client.dart';
import 'package:ark/src/domain/ark_execution_policy.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import '../support/fake_native.dart';

void main() {
  late Directory temp;
  late FakeOpener native;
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
  BarkArkClient build() => BarkArkClient(
    storagePath: temp.path,
    childProvider: FakeChild(),
    transactionVerifier: FakeVerifier(),
    executionPolicy: FakePolicy(),
    executionMode: ArkExecutionMode.foreground,
    stageBudget: FakeBudget(),
    opener: native,
    claimDelivery: FakeClaimDelivery(native),
    preflight: FakePreflight(),
    clock: () => DateTime.utc(201, 11, 16),
  );
  setUp(() {
    temp = Directory.systemTemp.createTempSync('ark-interrupted-payment-');
    native = FakeOpener();
    client = build();
  });
  tearDown(() async {
    await client.close();
    temp.deleteSync(recursive: true);
  });
  ArkVtxo coin(String id, ArkVtxoState state) => ArkVtxo(
    id: id,
    amount: Sats.fromInt(10000),
    expiryHeight: 1100,
    state: state,
  );
  ArkMovement payment(
    String id,
    ArkMovementStatus status,
    List<String> inputs,
    List<String> outputs,
  ) => ArkMovement(
    id: id,
    kind: ArkMovementKind.payment,
    status: status,
    inputVtxoIds: inputs,
    outputVtxoIds: outputs,
  );
  const spendable = ArkVtxoState.spendable,
      locked = ArkVtxoState.locked,
      spent = ArkVtxoState.spent;

  test('a wallet opens after the app stopped inside a payment that spent the '
      'change of an earlier one', () async {
    // Payment 1 in flight: its amount locked in "htlc1", its change in "b" and "c".
    native.inventoryOverride = [
      coin('a', spent),
      coin('htlc1', locked),
      coin('b', spendable),
      coin('c', spendable),
    ];
    native.movementEvidence = [
      payment('1', ArkMovementStatus.pending, ['a', 'htlc1'], ['b', 'c']),
    ];
    expect(
      await client.create(config),
      isA<Ok<ArkSnapshot, ArkWalletFailure>>(),
    );

    // The app is killed while payment 2 spends "b": the new coins are saved, the movement does not name them yet.
    native.inventoryOverride = [
      coin('a', spent),
      coin('htlc1', locked),
      coin('b', spent),
      coin('c', spendable),
      coin('htlc2', locked),
      coin('d', spendable),
    ];
    native.movementEvidence = [
      payment('1', ArkMovementStatus.pending, ['a', 'htlc1'], ['b', 'c']),
      payment('2', ArkMovementStatus.pending, ['b'], []),
    ];
    await client.close();
    client = build();
    final reopened = await client.create(config);
    expect(reopened, isA<Ok<ArkSnapshot, ArkWalletFailure>>());

    // Payment 1 completes.
    native.inventoryOverride = [
      coin('a', spent),
      coin('htlc1', spent),
      coin('b', spent),
      coin('c', spendable),
      coin('htlc2', locked),
      coin('d', spendable),
    ];
    native.movementEvidence = [
      payment('1', ArkMovementStatus.successful, ['a', 'htlc1'], ['b', 'c']),
      payment('2', ArkMovementStatus.pending, ['b'], []),
    ];
    expect(
      await client.synchronize(account, renew: false),
      isA<Ok<ArkPassOutcome, ArkWalletFailure>>(),
    );
    await client.close();
    client = build();
    final again = await client.create(config);
    expect(again, isA<Ok<ArkSnapshot, ArkWalletFailure>>());
    final states = {
      for (final v in (again as Ok<ArkSnapshot, ArkWalletFailure>).value.vtxos)
        v.id: v.state.name,
    };
    expect(states['htlc1'], 'spent');
    expect(states['b'], 'unknown');

    // The library resumes payment 2 and names its coins.
    native.movementEvidence = [
      payment('1', ArkMovementStatus.successful, ['a', 'htlc1'], ['b', 'c']),
      payment('2', ArkMovementStatus.pending, ['b', 'htlc2'], ['d']),
    ];
    final resumed = await client.synchronize(account, renew: false);
    final after = {
      for (final v
          in (resumed as Ok<ArkPassOutcome, ArkWalletFailure>)
              .value
              .snapshot
              .vtxos)
        v.id: v.state.name,
    };
    expect(after['b'], 'spent');
  });
}
