import 'package:ark/ark.dart';
import 'package:ark/ark_setup.dart' show ArkStageBudget;
import 'package:bull_ark/ark_maintenance_setup.dart';
import 'package:bull_ark/ark_wallet_setup.dart'
    show WalletArkExpiryPayoutDestination;
import 'package:bull_ark/src/data/ark_repository_impl.dart';
import 'package:bull_ark/src/domain/ark_expiry_payout_destination_port.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/domain/repositories/ark_account_registry_repository.dart';
import 'package:bull_ark/src/domain/usecases/sweep_ark_expiry_payouts_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'ark_claim_recovery_test.dart' show journal, saved;
import 'ark_expiry_warning_test.dart' show Reminders;
import 'ark_operations_test.dart' show account;
import 'fake_ark_client.dart';

class _Budget implements ArkStageBudget {
  bool allowed = true;
  @override
  bool get mayAdmitNextStage => allowed;
}

class _Destination implements ArkExpiryPayoutDestinationPort {
  final calls = <String>[];
  Result<String, ArkFailure> address = const Ok('bcrt1qsecure');
  @override
  Future<Result<String, ArkFailure>> labelledAddress(
    ArkAccountId account,
  ) async {
    calls.add('address');
    return address;
  }

  @override
  Future<void> labelTransaction(ArkAccountId account, String txid) async =>
      calls.add('label $txid');
}

class _NoAccounts implements ArkAccountRegistryRepository {
  @override
  Future<Result<void, ArkFailure>> publish(ArkAccountConfig config) async =>
      const Ok(null);
  @override
  Future<Result<List<ArkAccountConfig>, ArkFailure>> list() async =>
      const Ok([]);
}

void main() {
  const txid = 'sweep-txid';
  late FakeArkClient client;
  late _Budget budget;
  late _Destination destination;
  late SweepArkExpiryPayoutsUsecase usecase;

  setUp(() {
    client = FakeArkClient()
      ..snapshot = Ok(journal())
      ..submitted = Ok(saved(status: ArkOperationStatus.pending))
      ..pass = Ok(
        ArkPassOutcome(snapshot: journal(), completedStages: {ArkStage.vtxos}),
      )
      ..swept = const Ok(txid);
    budget = _Budget();
    destination = _Destination();
    usecase = SweepArkExpiryPayoutsUsecase(
      ArkRepositoryImpl(client),
      budget,
      destination,
    );
  });

  group('usecase', () {
    test('no address is taken while no payout is found', () async {
      client.swept = const Ok(null);
      expect(await usecase.execute(account()), isA<Ok<String?, ArkFailure>>());
      expect(client.calls, ['sweepExpiryPayouts']);
      expect(destination.calls, isEmpty);
    });

    test('a found payout goes to a labelled address and its transaction is '
        'labelled', () async {
      client.sweepFindsPayout = true;
      expect(
        await usecase.execute(account()),
        isA<Ok<String?, ArkFailure>>().having((r) => r.value, 'txid', txid),
      );
      expect(client.sweepDestination, 'bcrt1qsecure');
      expect(destination.calls, ['address', 'label $txid']);
    });

    test('nothing is sent to an address that could not be labelled', () async {
      client.sweepFindsPayout = true;
      destination.address = const Err(ArkFeatureStorageFailure());
      expect(
        await usecase.execute(account()),
        isA<Ok<String?, ArkFailure>>().having((r) => r.value, 'txid', isNull),
      );
      expect(client.sweepDestination, isNull);
      expect(destination.calls, ['address']);
    });

    test('an exhausted budget asks nothing', () async {
      budget.allowed = false;
      expect(
        await usecase.execute(account()),
        isA<Err<String?, ArkFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<ArkOperationBusyFailure>(),
        ),
      );
      expect(client.calls, isEmpty);
    });
  });

  group('destination', () {
    late List<Object?> asked;
    WalletArkExpiryPayoutDestination build({
      Result<String, ArkFailure> wallet = const Ok('secure-wallet'),
      Result<void, ArkFailure> labelled = const Ok(null),
    }) => WalletArkExpiryPayoutDestination(
      sourceWallet: (id) async => wallet,
      nextAddress: (walletId) async {
        asked.add('next $walletId');
        return const Ok('bcrt1qfresh');
      },
      label: (walletId, {address, transactionId}) async {
        asked.add('label $walletId $address $transactionId');
        return labelled;
      },
    );
    setUp(() => asked = []);

    test('the address of the account\'s own wallet is labelled before it is '
        'given', () async {
      expect(
        await build().labelledAddress(account()),
        isA<Ok<String, ArkFailure>>().having(
          (r) => r.value,
          'value',
          'bcrt1qfresh',
        ),
      );
      expect(asked, [
        'next secure-wallet',
        'label secure-wallet bcrt1qfresh null',
      ]);
    });

    test('an address that could not be labelled is not given', () async {
      expect(
        await build(labelled: const Err(ArkFeatureStorageFailure()))
            .labelledAddress(account()),
        isA<Err<String, ArkFailure>>(),
      );
    });

    test('a changed wallet selection reveals no address', () async {
      expect(
        await build(wallet: const Err(ArkDisabledFailure()))
            .labelledAddress(account()),
        isA<Err<String, ArkFailure>>().having(
          (r) => r.failure,
          'failure',
          isA<ArkDisabledFailure>(),
        ),
      );
      expect(asked, isEmpty);
    });

    test('the sweep transaction is labelled in the same wallet', () async {
      await build().labelTransaction(account(), txid);
      expect(asked, ['label secure-wallet null $txid']);
    });
  });

  group('maintenance', () {
    ArkMaintenance maintenance({ArkExpiryPayoutDestinationPort? payouts}) =>
        ArkMaintenance(
          client: client,
          reminders: Reminders(),
          accounts: _NoAccounts(),
          budget: budget,
          payoutDestination: payouts,
        );

    test('the foreground sweeps last, after the pass that records '
        'payouts', () async {
      expect(
        await maintenance(payouts: destination).runForeground(account()),
        isA<Ok<void, ArkFailure>>(),
      );
      expect(client.calls.last, 'sweepExpiryPayouts');
      expect(
        client.calls.indexOf('renew'),
        lessThan(client.calls.indexOf('sweepExpiryPayouts')),
      );
    });

    test('a host that cannot receive payouts is asked nothing', () async {
      expect(
        await maintenance().runForeground(account()),
        isA<Ok<void, ArkFailure>>(),
      );
      expect(client.calls, isNot(contains('sweepExpiryPayouts')));
    });

    test('a failed sweep is reported after the other lanes ran', () async {
      client.swept = const Err(ArkUnavailableFailure());
      expect(
        await maintenance(payouts: destination).runForeground(account()),
        isA<Err<void, ArkFailure>>(),
      );
      expect(client.calls, contains('claimAuthorized'));
    });
  });
}
