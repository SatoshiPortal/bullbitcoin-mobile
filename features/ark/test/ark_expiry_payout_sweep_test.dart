import 'package:ark/ark.dart';
import 'package:ark/ark_setup.dart' show ArkStageBudget;
import 'package:bull_ark/ark_maintenance_setup.dart';
import 'package:bull_ark/ark_wallet_setup.dart'
    show WalletArkBitcoinDestination;
import 'package:bull_ark/src/data/ark_repository_impl.dart';
import 'package:bull_ark/src/domain/ark_exit_fee_port.dart';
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

/// The wallet the account belongs to, as the app hands it to Ark.
class _Wallet {
  final calls = <String>[];
  Result<String, ArkFailure> selected = const Ok('secure-wallet');
  Result<void, ArkFailure> labelled = const Ok(null);
  late final destination = WalletArkBitcoinDestination(
    sourceWallet: (id) async => selected,
    nextAddress: (walletId) async {
      calls.add('next $walletId');
      return const Ok('bcrt1qfresh');
    },
    label: (walletId, {address, transactionId}) async {
      calls.add('label $walletId $address $transactionId');
      return labelled;
    },
  );
}

/// The Secure Bitcoin wallet, asked to look for payments.
class _SecureBitcoin extends Fake implements ArkExitFeePort {
  int looked = 0;
  @override
  Future<void> synchronize(ArkAccountId account) async => looked++;
}

class _Accounts implements ArkAccountRegistryRepository {
  @override
  Future<Result<void, ArkFailure>> publish(ArkAccountConfig config) async =>
      const Ok(null);
  @override
  Future<Result<List<ArkAccountConfig>, ArkFailure>> list() async => Ok([
    ArkAccountConfig(
      id: account(),
      arkUrl: Uri.parse('https://ark.test'),
      primaryEsploraUrl: Uri.parse('https://esplora.test'),
    ),
  ]);
}

void main() {
  const txid = 'sweep-txid';
  late FakeArkClient client;
  late _Budget budget;
  late _Wallet wallet;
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
    wallet = _Wallet();
    usecase = SweepArkExpiryPayoutsUsecase(
      ArkRepositoryImpl(client),
      budget,
      wallet.destination,
    );
  });

  group('usecase', () {
    test('no address is taken while no payout is found', () async {
      client.swept = const Ok(null);
      expect(await usecase.execute(account()), isA<Ok<String?, ArkFailure>>());
      expect(client.calls, ['sweepExpiryPayouts']);
      expect(wallet.calls, isEmpty);
    });

    test('a found payout goes to a labelled address and its transaction is '
        'labelled', () async {
      client.sweepFindsPayout = true;
      expect(
        await usecase.execute(account()),
        isA<Ok<String?, ArkFailure>>().having((r) => r.value, 'txid', txid),
      );
      expect(client.sweepDestination, 'bcrt1qfresh');
      expect(wallet.calls, [
        'next secure-wallet',
        'label secure-wallet bcrt1qfresh null',
        'label secure-wallet null $txid',
      ]);
    });

    test('nothing is sent to an address that could not be labelled', () async {
      client.sweepFindsPayout = true;
      wallet.labelled = const Err(ArkFeatureStorageFailure());
      expect(
        await usecase.execute(account()),
        isA<Ok<String?, ArkFailure>>().having((r) => r.value, 'txid', isNull),
      );
      expect(client.sweepDestination, isNull);
      expect(wallet.calls, [
        'next secure-wallet',
        'label secure-wallet bcrt1qfresh null',
      ]);
    });

    test('a changed wallet selection reveals no address', () async {
      client.sweepFindsPayout = true;
      wallet.selected = const Err(ArkDisabledFailure());
      expect(
        await usecase.execute(account()),
        isA<Ok<String?, ArkFailure>>().having((r) => r.value, 'txid', isNull),
      );
      expect(client.sweepDestination, isNull);
      expect(wallet.calls, isEmpty);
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

  group('maintenance', () {
    ArkMaintenance maintenance({
      WalletArkBitcoinDestination? payouts,
      Future<void> Function(ArkAccountId account, String txid)? labelClaim,
      ArkExitFeePort? secureBitcoin,
    }) => ArkMaintenance(
      exitFees: secureBitcoin,
      client: client,
      reminders: Reminders(),
      accounts: _Accounts(),
      budget: budget,
      payoutDestination: payouts,
      labelClaim: labelClaim,
    );

    test('the transaction that claims an exit is named', () async {
      final claim = saved(status: ArkOperationStatus.pending);
      client.claimed = Ok([claim, saved(summary: false)]);
      final named = <(ArkAccountId, String)>[];
      expect(
        await maintenance(
          labelClaim: (account, txid) async => named.add((account, txid)),
        ).runExits(account()),
        isA<Ok<void, ArkFailure>>(),
      );
      expect(named, [(account(), claim.claimRecovery!.txid)]);
    });

    test('Secure Bitcoin looks for what a claim or a payout sends '
        'it', () async {
      final secureBitcoin = _SecureBitcoin();
      final open = maintenance(
        payouts: wallet.destination,
        secureBitcoin: secureBitcoin,
      );
      client
        ..claimed = const Ok([])
        ..swept = const Ok(null);
      await open.runForeground(account());
      expect(secureBitcoin.looked, 0);

      client.claimed = Ok([saved(status: ArkOperationStatus.pending)]);
      await open.runExits(account());
      expect(secureBitcoin.looked, 1);

      client
        ..claimed = const Ok([])
        ..swept = const Ok(txid);
      await open.runForeground(account());
      expect(secureBitcoin.looked, 2);
    });

    test('the foreground sweeps last, after the pass that records '
        'payouts', () async {
      expect(
        await maintenance(payouts: wallet.destination).runForeground(account()),
        isA<Ok<void, ArkFailure>>(),
      );
      expect(client.calls.last, 'sweepExpiryPayouts');
      expect(
        client.calls.indexOf('renew'),
        lessThan(client.calls.indexOf('sweepExpiryPayouts')),
      );
    });

    test('a payout that completes while the app is open is sent on '
        'once', () async {
      ArkSnapshot shown(List<ArkExpiryPayout> payouts) => ArkSnapshot(
        account: account(),
        revision: 1,
        observedAt: DateTime.utc(2027),
        spendable: Sats.zero,
        pending: Sats.zero,
        vtxos: [
          for (final (i, payout) in payouts.indexed)
            ArkVtxo(
              id: '$i',
              amount: Sats.fromInt(1000),
              expiryHeight: 1,
              state: ArkVtxoState.spent,
              payout: payout,
            ),
        ],
      );
      final open = maintenance(payouts: wallet.destination);
      int sweeps() =>
          client.calls.where((c) => c == 'sweepExpiryPayouts').length;

      await open.sweepNewPayouts(account(), shown([.pending]));
      expect(sweeps(), 0);
      final swept = client.swept;
      client.swept = const Err(ArkUnavailableFailure());
      await open.sweepNewPayouts(account(), shown([.paid]));
      client.swept = swept;
      await open.sweepNewPayouts(account(), shown([.paid]));
      await open.sweepNewPayouts(account(), shown([.paid]));
      expect(sweeps(), 2);
      await open.sweepNewPayouts(account(), shown([.paid, .paid]));
      expect(sweeps(), 3);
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
        await maintenance(payouts: wallet.destination).runForeground(account()),
        isA<Err<void, ArkFailure>>(),
      );
      expect(client.calls, contains('claimAuthorized'));
    });
  });
}
