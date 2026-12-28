import 'package:ark/ark.dart';
import 'package:ark/ark_setup.dart' show ArkUnlimitedStageBudget;
import 'package:bull_ark/ark_maintenance_setup.dart';
import 'package:bull_ark/src/domain/ark_bitcoin_destination_port.dart';
import 'package:bull_ark/src/domain/ark_autoswap_settings.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/domain/repositories/ark_account_registry_repository.dart';
import 'package:bull_ark/src/domain/repositories/ark_autoswap_repository.dart';
import 'package:bull_ark/src/presentation/ark_autoswap_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'ark_expiry_warning_test.dart' show Reminders;
import 'ark_operations_test.dart' show Preferences, account;
import 'fake_ark_client.dart';

const _tip = 1000;

class Store implements ArkAutoswapRepository {
  ArkAutoswapSettings chosen = const ArkAutoswapSettings();
  ArkAutoswapTransfer? current;
  bool unreadable = false;

  /// What the settings become after they were read this many times.
  (int, ArkAutoswapSettings)? changes;
  int reads = 0;
  @override
  Future<Result<ArkAutoswapSettings, ArkFailure>> settings(
    ArkAccountId account,
  ) async {
    if (unreadable) return const Err(ArkFeatureStorageFailure());
    if (changes case (final after, final next) when reads++ >= after) {
      return Ok(next);
    }
    return Ok(chosen);
  }

  @override
  Future<Result<void, ArkFailure>> saveSettings(
    ArkAccountId account,
    ArkAutoswapSettings settings,
  ) async {
    chosen = settings;
    return const Ok(null);
  }

  @override
  Future<Result<ArkAutoswapTransfer?, ArkFailure>> transfer(
    ArkAccountId account,
  ) async => Ok(current);
  @override
  Future<Result<void, ArkFailure>> saveTransfer(
    ArkAccountId account,
    ArkAutoswapTransfer? transfer,
  ) async {
    current = transfer;
    return const Ok(null);
  }
}

class Destination implements ArkBitcoinDestinationPort {
  final calls = <String>[];
  bool refuses = false;
  @override
  Future<Result<String, ArkFailure>> defaultWallet(
    ArkAccountId account,
  ) async => const Ok('secure');
  @override
  Future<Result<String, ArkFailure>> labelledAddress(String walletId) async {
    calls.add('address $walletId');
    return refuses
        ? const Err(ArkServiceUnavailableFailure())
        : Ok('bcrt1q$walletId${calls.length}');
  }

  @override
  Future<Result<void, ArkFailure>> labelTransaction(
    String walletId,
    String txid,
  ) async {
    calls.add('label $walletId $txid');
    return const Ok(null);
  }
}

class Accounts implements ArkAccountRegistryRepository {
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

/// Prices a payment as the native wallet does: the fee comes on top and the soonest expiring VTXOs are taken first.
class Client extends FakeArkClient {
  List<ArkVtxo> vtxos = [];
  List<ArkMovement> movements = [];
  List<ArkOperation> operations = [];
  List<String> failedStages = [];
  int fee = 1000;
  ArkOperationStatus outcome = ArkOperationStatus.pending;
  ArkWalletFailure? refusal;

  /// How many more synchronizations find the wallet busy.
  int busy = 0;
  final quoted_ = <ArkPaymentQuoteRequest>[];
  final submitted_ = <ArkConfirmQuote>[];

  @override
  Result<ArkSnapshot, ArkWalletFailure> get snapshot => Ok(_snapshot);
  ArkSnapshot get _snapshot => ArkSnapshot(
    account: account(),
    revision: 1,
    observedAt: DateTime.utc(2026),
    tipHeight: _tip,
    stale: false,
    spendable: Sats(
      vtxos.fold(BigInt.zero, (sum, vtxo) => sum + vtxo.amount.value),
    ),
    vtxos: vtxos,
    vtxoCompleteness: ArkSectionCompleteness.complete,
    recovery: ArkRecoveryStatus.complete,
    movements: movements,
    operations: operations,
  );
  @override
  Result<ArkPassOutcome, ArkWalletFailure> get pass => busy-- > 0
      ? const Err(ArkWriterBusyFailure())
      : Ok(
          ArkPassOutcome(
            snapshot: _snapshot,
            completedStages: {ArkStage.vtxos},
            failedStages: failedStages,
          ),
        );
  @override
  Future<Result<ArkQuote, ArkWalletFailure>> quote(
    ArkAccountId id,
    ArkQuoteRequest request,
  ) async {
    calls.add('quote');
    final payment = request as ArkPaymentQuoteRequest;
    quoted_.add(payment);
    final gross = payment.amount.value + BigInt.from(fee);
    var sum = BigInt.zero;
    final selected = <String>[];
    for (final vtxo in [
      ...vtxos,
    ]..sort((a, b) => a.expiryHeight.compareTo(b.expiryHeight))) {
      if (sum >= gross) break;
      selected.add(vtxo.id);
      sum += vtxo.amount.value;
    }
    return Ok(
      ArkQuote(
        id: 'quote-${quoted_.length}',
        account: id,
        generation: 1,
        kind: ArkOperationKind.payment,
        amount: Sats(gross),
        fee: Sats.fromInt(fee),
        net: payment.amount,
        selectedIds: selected,
        observedTip: _tip,
        validUntil: DateTime.utc(2100),
        chainSource: Uri.parse('https://chain.example'),
        configGeneration: 1,
      ),
    );
  }

  @override
  Future<Result<ArkOperation, ArkWalletFailure>> submit(
    ArkAccountId id,
    ArkSubmission submission,
  ) async {
    calls.add('submit');
    if (refusal case final failure?) return Err(failure);
    final confirm = submission as ArkConfirmQuote;
    submitted_.add(confirm);
    final operation = _operation(confirm.operationId, outcome);
    operations = [...operations, operation];
    return Ok(operation);
  }
}

ArkOperation _operation(String id, ArkOperationStatus status) => ArkOperation(
  id: id,
  kind: ArkOperationKind.payment,
  status: status,
  chainSource: Uri.parse('https://chain.example'),
  configGeneration: 1,
);

ArkVtxo _coin(String id, int sats, int blocksLeft) => ArkVtxo(
  id: id,
  amount: Sats.fromInt(sats),
  expiryHeight: _tip + blocksLeft,
  state: ArkVtxoState.spendable,
);

void main() {
  late Client client;
  late Store store;
  late Destination destination;
  late ArkMaintenance maintenance;
  late Preferences preferences;

  setUp(() {
    client = Client()..vtxos = [_coin('old', 600000, 300)];
    store = Store();
    destination = Destination();
    preferences = Preferences();
    maintenance = ArkMaintenance(
      client: client,
      reminders: Reminders(),
      accounts: Accounts(),
      budget: const ArkUnlimitedStageBudget(),
      autoswapHost: (
        autoswap: store,
        destination: destination,
        preferences: preferences,
      ),
    );
  });
  Future<Result<void, ArkFailure>> pass() =>
      maintenance.runForeground(account());

  test('waits for another sync instead of giving up', () async {
    client.busy = 1;
    expect(await pass(), isA<Ok<void, ArkFailure>>());
    expect(client.submitted_, hasLength(1));
  });

  test('renewal waits as well, when autoswap is off', () async {
    store.chosen = const ArkAutoswapSettings(enabled: false);
    client.busy = 1;
    expect(await pass(), isA<Ok<void, ArkFailure>>());
    expect(client.calls.where((call) => call == 'renew'), hasLength(2));
  });

  test(
    'sends the excess over the target, fee included, before renewal',
    () async {
      expect(await pass(), isA<Ok<void, ArkFailure>>());
      expect(
        client.calls.indexOf('submit'),
        lessThan(client.calls.indexOf('renew')),
      );
      expect(client.calls.indexOf('submit'), greaterThan(-1));
      // 600,000 - 250,000 kept - 1,000 fee.
      expect(client.quoted_.last.amount, Sats.fromInt(349000));
      expect(client.quoted_.last.destination.value, 'bcrt1qsecure1');
      expect(client.submitted_.single.quoteId, 'quote-2');
      expect(store.current?.operationId, client.submitted_.single.operationId);
    },
  );

  test('the trigger itself is enough, one sat less is not', () async {
    client.vtxos = [_coin('a', 499999, 300)];
    await pass();
    expect(client.calls, isNot(contains('quote')));
    client.vtxos = [_coin('a', 500000, 300)];
    await pass();
    expect(client.submitted_, hasLength(1));
  });

  test('moves only what is close to expiry', () async {
    client.vtxos = [_coin('near', 100000, 1007), _coin('far', 900000, 1008)];
    await pass();
    expect(client.quoted_.last.amount, Sats.fromInt(99000));
    expect(client.submitted_, hasLength(1));
  });

  test('waits while nothing, or too little, is close to expiry', () async {
    client.vtxos = [_coin('near', 49999, 300), _coin('far', 900000, 4000)];
    await pass();
    expect(client.calls, isNot(contains('quote')));
    expect(client.calls, contains('renew'));
    expect(destination.calls, isEmpty);
  });

  test('never quotes a VTXO outside the window into a transfer', () async {
    // Exactly the expiring VTXO is worth moving, yet the fee grows between the two quotes.
    client.vtxos = [_coin('near', 100000, 300), _coin('far', 900000, 4000)];
    final growing = _GrowingFee()..vtxos = client.vtxos;
    maintenance = ArkMaintenance(
      client: growing,
      reminders: Reminders(),
      accounts: Accounts(),
      budget: const ArkUnlimitedStageBudget(),
      autoswapHost: (
        autoswap: store,
        destination: destination,
        preferences: preferences,
      ),
    );
    await pass();
    expect(growing.quoted_, hasLength(2));
    expect(growing.submitted_, isEmpty);
    expect(growing.calls, contains('renew'));
  });

  test('a fee above the limit sends nothing, still renews, and keeps the '
      'address for the next try', () async {
    client.fee = 11000; // 3.2% of 339,000
    expect(await pass(), isA<Ok<void, ArkFailure>>());
    expect(client.submitted_, isEmpty);
    expect(client.calls, contains('renew'));
    client.fee = 1000;
    await pass();
    expect(client.submitted_, hasLength(1));
    expect(destination.calls, ['address secure']);
  });

  test('nothing moves when off or on broken amounts', () async {
    for (final settings in [
      const ArkAutoswapSettings(enabled: false),
      const ArkAutoswapSettings(enabled: true, triggerSats: 300000),
    ]) {
      store.chosen = settings;
      expect(await pass(), isA<Ok<void, ArkFailure>>());
    }
    expect(client.calls, isNot(contains('sync')));
    expect(client.calls, isNot(contains('quote')));
    expect(client.calls, contains('renew'));
  });

  test('while Ark is off nothing is sent and the pass is no failure', () async {
    preferences.enabled = false;
    expect(await pass(), isA<Ok<void, ArkFailure>>());
    expect(client.submitted_, isEmpty);
    expect(client.calls, contains('renew'));
  });

  test('switched off while pricing, nothing is sent', () async {
    store.changes = (1, const ArkAutoswapSettings(enabled: false));
    await pass();
    expect(client.calls, contains('quote'));
    expect(client.submitted_, isEmpty);
  });

  test('a failure is reported and renewal runs all the same', () async {
    for (final fail in [
      () => store.unreadable = true,
      () {
        store.unreadable = false;
        destination.refuses = true;
      },
      () {
        destination.refuses = false;
        client.refusal = const ArkUnavailableFailure();
      },
    ]) {
      client.calls.clear();
      fail();
      expect(await pass(), isA<Err<void, ArkFailure>>());
      expect(client.calls, contains('renew'));
      expect(client.calls, contains('claimAuthorized'));
    }
    expect(client.submitted_, isEmpty);
  });

  test('an incomplete observation prices nothing', () async {
    client.failedStages = ['server'];
    await pass();
    expect(client.calls, isNot(contains('quote')));
  });

  test('an unclear outcome is never followed by a second transfer', () async {
    client.outcome = ArkOperationStatus.outcomeUnknown;
    await pass();
    await pass();
    expect(client.submitted_, hasLength(1));
    // Proven not sent: the same address serves the next one.
    client
      ..operations = [
        _operation(
          client.submitted_.single.operationId,
          ArkOperationStatus.failed,
        ),
      ]
      ..outcome = ArkOperationStatus.pending;
    await pass();
    expect(client.submitted_, hasLength(2));
    expect(destination.calls, ['address secure']);
  });

  test('the transaction is labelled once seen, then a new address is '
      'used', () async {
    await pass();
    client
      ..movements = [
        ArkMovement(
          id: '1',
          kind: ArkMovementKind.payment,
          status: ArkMovementStatus.pending,
          isOnchainSend: true,
          transactionId: 'txid',
          sentTo: ['bcrt1qsecure1'],
        ),
      ]
      ..vtxos = [_coin('left', 250000, 300)];
    await pass();
    expect(destination.calls, ['address secure', 'label secure txid']);
    expect(store.current, isNull);
    await pass();
    expect(destination.calls, hasLength(2));
    client.vtxos = [_coin('more', 700000, 300)];
    await pass();
    expect(client.quoted_.last.destination.value, 'bcrt1qsecure3');
  });

  ArkMovement paying(ArkMovementStatus status, String address) => ArkMovement(
    id: address,
    kind: ArkMovementKind.payment,
    status: status,
    isOnchainSend: true,
    sentTo: [address],
  );

  test('a transfer that succeeded without a transaction id is over', () async {
    await pass();
    client
      ..movements = [paying(ArkMovementStatus.successful, 'bcrt1qsecure1')]
      ..vtxos = [_coin('left', 250000, 300)];
    await pass();
    expect(destination.calls, ['address secure']);
    expect(store.current, isNull);
  });

  test('a transfer still pending without a transaction id is waited '
      'for', () async {
    await pass();
    client.movements = [paying(ArkMovementStatus.pending, 'bcrt1qsecure1')];
    await pass();
    expect(client.submitted_, hasLength(1));
    expect(store.current?.operationId, isNotNull);
  });

  test('a transfer the wallet marked failed is over, and its address is not '
      'used again', () async {
    client.outcome = ArkOperationStatus.outcomeUnknown;
    await pass();
    client.movements = [paying(ArkMovementStatus.failed, 'bcrt1qsecure1')];
    await pass();
    expect(client.submitted_, hasLength(2));
    expect(client.quoted_.last.destination.value, 'bcrt1qsecure2');
    // The earlier failure says nothing about the transfer now in flight.
    await pass();
    expect(client.submitted_, hasLength(2));
  });

  test('a chosen wallet receives instead, at its own address', () async {
    client.fee = 11000;
    await pass();
    store.chosen = const ArkAutoswapSettings(
      enabled: true,
      recipientWalletId: 'other',
    );
    client.fee = 1000;
    await pass();
    expect(destination.calls, ['address secure', 'address other']);
    expect(client.quoted_.last.destination.value, 'bcrt1qother2');
    expect(store.current?.walletId, 'other');
  });

  test('the rules refuse the amounts the Liquid autoswap refuses', () {
    ArkAutoswapViolation? check(int trigger, int target, double fee) =>
        ArkAutoswapSettings(
          enabled: true,
          triggerSats: trigger,
          targetSats: target,
          maxFeePercent: fee,
        ).violation;
    expect(check(500000, 250000, 3), isNull);
    expect(check(499999, 250000, 3), ArkAutoswapViolation.triggerTooLow);
    expect(check(500000, 49999, 3), ArkAutoswapViolation.targetTooLow);
    expect(check(500000, 250000, 10.1), ArkAutoswapViolation.feeInvalid);
    expect(check(500000, 250000, 0), ArkAutoswapViolation.feeInvalid);
  });

  group('cubit', () {
    test('switches the transfers and keeps the amounts', () async {
      store.chosen = const ArkAutoswapSettings(triggerSats: 900000);
      final cubit = ArkAutoswapCubit(store, null, account: account());
      addTearDown(cubit.close);
      expect(await cubit.setEnabled(false), isFalse);
      await cubit.load();
      expect(await cubit.setEnabled(false), isTrue);
      expect(store.chosen.enabled, isFalse);
      expect(store.chosen.triggerSats, 900000);
    });

    test('unreadable settings are never replaced', () async {
      store.unreadable = true;
      final before = store.chosen;
      final cubit = ArkAutoswapCubit(store, null, account: account());
      addTearDown(cubit.close);
      await cubit.load();
      expect(cubit.state.failure, isA<ArkFeatureStorageFailure>());
      expect(await cubit.setEnabled(true), isFalse);
      expect(store.chosen, same(before));
    });
  });
}

class _GrowingFee extends Client {
  @override
  Future<Result<ArkQuote, ArkWalletFailure>> quote(
    ArkAccountId id,
    ArkQuoteRequest request,
  ) {
    fee += 500;
    return super.quote(id, request);
  }
}
