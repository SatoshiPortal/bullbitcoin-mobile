import 'dart:async';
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
  T ok<T>(Result<T, ArkWalletFailure> result) {
    if (result case Ok(:final value)) return value;
    throw StateError('Expected Ok, got $result');
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('ark-receive-address-');
    native = FakeOpener();
    client = BarkArkClient(
      storagePath: temp.path,
      childProvider: FakeChild(),
      transactionVerifier: FakeVerifier(),
      executionPolicy: FakePolicy(),
      executionMode: ArkExecutionMode.foreground,
      stageBudget: FakeBudget(),
      opener: native,
      claimDelivery: FakeClaimDelivery(native),
      preflight: FakePreflight(),
      clock: () => DateTime.utc(2026, 11, 17),
    );
  });
  tearDown(() async {
    await client.close();
    temp.deleteSync(recursive: true);
  });

  Future<String> address() async =>
      ok(await client.receive(account, ArkReceiveRequest.arkAddress())).value;
  Future<void> sync() async =>
      ok(await client.synchronize(account, renew: false));
  ArkMovement payment(ArkMovementDirection direction, DateTime at) =>
      ArkMovement(
        id: '1',
        kind: ArkMovementKind.payment,
        status: ArkMovementStatus.successful,
        direction: direction,
        createdAt: at,
      );

  test('the address is shown without opening the wallet', () async {
    ok(await client.create(config));
    final opens = native.opens;
    expect(await address(), 'address-1');
    expect(await address(), 'address-1');
    expect(native.opens, opens);
  });

  test('the address is shown while a sync holds the wallet', () async {
    ok(await client.create(config));
    final pass = client.synchronize(account, renew: false);
    var synchronizing = true;
    unawaited(pass.whenComplete(() => synchronizing = false));
    expect(await address(), 'address-1');
    expect(synchronizing, isTrue);
    ok(await pass);
  });

  test('a sync keeps the address until a payment came in', () async {
    ok(await client.create(config));
    native.movementEvidence = [
      payment(ArkMovementDirection.incoming, DateTime.utc(2026, 11, 16)),
      payment(ArkMovementDirection.outgoing, DateTime.utc(2026, 11, 18)),
    ];
    await sync();
    expect(await address(), 'address-1');
    native.movementEvidence = [
      payment(ArkMovementDirection.incoming, DateTime.utc(2026, 11, 17)),
    ];
    await sync();
    expect(await address(), 'address-2');
  });
}
