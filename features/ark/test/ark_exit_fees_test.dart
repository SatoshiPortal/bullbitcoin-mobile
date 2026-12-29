import 'dart:typed_data';

import 'package:ark/ark.dart';
import 'package:ark/ark_setup.dart' show ArkUnlimitedStageBudget;
import 'package:bull_ark/src/data/ark_repository_impl.dart';
import 'package:bull_ark/src/domain/ark_exit_fee_port.dart';
import 'package:bull_ark/src/domain/ark_exit_funding.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/domain/usecases/run_ark_exits_usecase.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'ark_operations_test.dart' show account;
import 'fake_ark_client.dart';

/// Secure Bitcoin: refuses with [refusal], or sends what it signed.
final class _SecureBitcoin implements ArkExitFeePort {
  final calls = <String>[];
  ArkFailure? refusal;
  bool recorded = true;
  int total = 0, unconfirmed = 0;

  @override
  Future<Result<bool, ArkFailure>> pay(
    ArkAccountId account,
    ArkExitFee fee, {
    required Future<Result<bool, ArkFailure>> Function(Uint8List child)
    broadcast,
  }) async {
    calls.add('pay ${fee.exitTxid}');
    if (refusal case final failure?) return Err(failure);
    return switch (await broadcast(Uint8List.fromList([1]))) {
      Ok(value: true) => Ok(recorded),
      final other => other,
    };
  }

  @override
  Future<void> synchronize(ArkAccountId account) async => calls.add('sync');

  @override
  Future<Result<({Sats total, Sats unconfirmed}), ArkFailure>> funds(
    ArkAccountId account,
  ) async =>
      Ok((total: Sats.fromInt(total), unconfirmed: Sats.fromInt(unconfirmed)));
}

ArkExitFees due(
  List<String> exits, {
  int remaining = 3000,
  int exiting = 100000,
}) => ArkExitFees(
  due: [
    for (final exit in exits)
      ArkExitFee(
        exitTxid: exit,
        anchor: (txId: exit, vout: 1),
        anchorAmount: Sats.zero,
        feeByCoins: [Sats.fromInt(300)],
      ),
  ],
  remaining: Sats.fromInt(remaining),
  exiting: Sats.fromInt(exiting),
);

void main() {
  late _SecureBitcoin wallet;
  late ArkExitFunding funding;
  late FakeArkClient client;
  late Future<void> Function() wait;
  Future<Result<void, ArkFailure>> pass() => ProgressArkExitsUsecase(
    ArkRepositoryImpl(client),
    const ArkUnlimitedStageBudget(),
    fees: wallet,
    funding: funding,
    wait: (_) => wait(),
  ).execute(account());

  setUp(() {
    wallet = _SecureBitcoin();
    funding = ArkExitFunding();
    client = FakeArkClient();
    wait = () async {};
  });

  test('every fee due is paid by Secure Bitcoin, once up to date', () async {
    client.progressed = Ok(due(['a', 'b']));
    expect(await pass(), isA<Ok>());
    expect(wallet.calls, ['sync', 'pay a', 'pay b']);
    expect(client.calls.where((call) => call == 'payExitFee'), hasLength(2));
    expect(funding.needsUser, isFalse);
  });

  test('a pass waits for another one to let go of the wallet', () async {
    client.progressed = const Err(ArkWriterBusyFailure());
    var waits = 0;
    wait = () async {
      if (++waits == 3) client.progressed = Ok(due(['a']));
    };
    expect(await pass(), isA<Ok>());
    expect(waits, 3);
    expect(wallet.calls, ['sync', 'pay a']);
  });

  test('a fee waits for another pass to let go of the wallet', () async {
    client.progressed = Ok(due(['a']));
    client.paid = const Err(ArkWriterBusyFailure());
    wait = () async => client.paid = const Ok(true);
    expect(await pass(), isA<Ok>());
    // Prepared once: the same payment is offered again.
    expect(wallet.calls, ['sync', 'pay a']);
    expect(client.calls.where((call) => call == 'payExitFee'), hasLength(2));
  });

  test('fees above what the coins are worth wait for lower ones', () async {
    // 300 sats payable now and 3,000 still to pay, for 2,999 sats of coins.
    client.progressed = Ok(due(['a'], exiting: 2999));
    expect(await pass(), isA<Ok>());
    client.progressed = Ok(due(['a'], remaining: 0, exiting: 299));
    expect(await pass(), isA<Ok>());
    expect(wallet.calls, isEmpty);
    expect(client.calls, isNot(contains('payExitFee')));
    expect((funding.feesTooHigh, funding.needed), (true, null));
    expect(funding.needsUser, isTrue);

    client.progressed = Ok(due(['a'], exiting: 3000));
    expect(await pass(), isA<Ok>());
    expect(wallet.calls, ['sync', 'pay a']);
    expect((funding.feesTooHigh, funding.needsUser), (false, false));
  });

  test('without a fee due the wallet is left alone', () async {
    funding.waitFor(Sats.fromInt(3000));
    client.progressed = Ok(ArkExitFees.none);
    expect(await pass(), isA<Ok>());
    expect(wallet.calls, isEmpty);
    expect(funding.needed, isNull);
  });

  test('a payment the wallet could not record stops the pass', () async {
    wallet.recorded = false;
    client.progressed = Ok(due(['a', 'b']));
    expect(await pass(), isA<Ok>());
    expect(wallet.calls, ['sync', 'pay a']);
    expect(funding.needsUser, isFalse);
  });

  group('when Secure Bitcoin cannot pay', () {
    setUp(() {
      wallet.refusal = const ArkPaymentInsufficientFundsFailure();
      client.progressed = Ok(due(['a']));
    });

    test('an empty wallet asks for what the whole exit still needs', () async {
      wallet.total = 500;
      expect(await pass(), isA<Ok>());
      expect(funding.needed, Sats.fromInt(3500));
      expect(funding.needsUser, isTrue);
    });

    test('change that has yet to confirm is waited for silently', () async {
      wallet
        ..total = 50000
        ..unconfirmed = 50000;
      expect(await pass(), isA<Ok>());
      expect(funding.needsUser, isFalse);
    });

    test('coins that cannot be used ask for more bitcoin', () async {
      wallet.total = 50000;
      expect(await pass(), isA<Ok>());
      expect(funding.needed, Sats.fromInt(1000));
    });

    test('a raise it cannot pay is not asked for', () async {
      client.progressed = Ok(due(['a'], remaining: 0));
      expect(await pass(), isA<Ok>());
      expect(funding.needsUser, isFalse);
    });

    test('adding bitcoin resumes the exit without the user', () async {
      await pass();
      expect(funding.needsUser, isTrue);
      wallet.refusal = null;
      await pass();
      expect(funding.needsUser, isFalse);
    });
  });

  group('when a pass fails', () {
    test('the user is told only when it fails again', () async {
      final changes = <bool>[];
      funding.changes.listen((_) => changes.add(funding.needsUser));
      wallet.refusal = const ArkServiceUnavailableFailure();
      client.progressed = Ok(due(['a']));
      expect(await pass(), isA<Err>());
      expect(funding.needsUser, isFalse);
      expect(await pass(), isA<Err>());
      expect(funding.stuck, isTrue);
      wallet.refusal = null;
      expect(await pass(), isA<Ok>());
      await pumpEventQueue();
      expect(changes, [true, false]);
    });

    test('a wallet busy with another pass is not a failure', () async {
      client.progressed = const Err(ArkWriterBusyFailure());
      await pass();
      await pass();
      await pass();
      expect(funding.needsUser, isFalse);
    });
  });
}
