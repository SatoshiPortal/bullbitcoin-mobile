/// Privileged maintenance composition for foreground and headless hosts.
library;

import 'package:ark/ark.dart';
import 'package:ark/ark_setup.dart';
import 'package:background_tasks/background_tasks.dart';
import 'package:primitives/primitives.dart';

import 'src/data/ark_background_task.dart';
import 'src/data/ark_operation_id.dart';
import 'src/data/ark_repository_impl.dart';
import 'src/domain/ark_bitcoin_destination_port.dart';
import 'src/domain/ark_busy_wait.dart';
import 'src/domain/ark_exit_funding.dart';
import 'src/domain/ark_failure.dart';
import 'src/domain/ark_exit_fee_port.dart';
import 'src/domain/repositories/ark_account_registry_repository.dart';
import 'src/domain/repositories/ark_autoswap_repository.dart';
import 'src/domain/repositories/ark_preferences_repository.dart';
import 'src/domain/repositories/ark_reminder_repository.dart';
import 'src/domain/usecases/confirm_ark_operation_usecase.dart';
import 'src/domain/usecases/quote_ark_operation_usecase.dart';
import 'src/domain/usecases/run_ark_autoswap_usecase.dart';
import 'src/domain/usecases/run_ark_exits_usecase.dart';
import 'src/domain/usecases/read_ark_usecase.dart';
import 'src/domain/usecases/run_ark_background_usecase.dart';
import 'src/domain/usecases/sweep_ark_expiry_payouts_usecase.dart';
import 'src/domain/usecases/update_ark_expiry_warning_usecase.dart';

export 'src/data/sqlite_ark_reminder_repository.dart';

/// What an autoswap needs besides the client.
typedef ArkAutoswapHost = ({
  ArkAutoswapRepository autoswap,
  ArkBitcoinDestinationPort destination,
  ArkPreferencesRepository preferences,
});

/// Runs the same protective pass in either execution mode. The host owns the
/// client and reminder store and must await their closure after admitted work.
final class ArkMaintenance {
  final ArkRepositoryImpl _repository;
  final ArkReminderRepository reminders;
  final ArkAccountRegistryRepository accounts;
  final ArkStageBudget budget;

  /// Pays waiting exits' fees from Secure Bitcoin; foreground only.
  final ArkExitFeePort? _exitFees;

  /// What waiting exits need, for the screens to show.
  final ArkExitFunding? _exitFunding;

  /// Where expiry payouts go on to in Secure Bitcoin; foreground only.
  final ArkBitcoinDestinationPort? _payoutDestination;

  /// Moves a large balance to Bitcoin; foreground only.
  final ArkAutoswapHost? _autoswapHost;

  /// Names the transaction that claims an emergency exit's funds, for the wallet it pays; foreground only.
  final Future<void> Function(ArkAccountId account, String txid)? _labelClaim;

  ArkMaintenance({
    required ArkClient client,
    required this.reminders,
    required this.accounts,
    required this.budget,
    this._exitFees,
    this._exitFunding,
    this._payoutDestination,
    this._autoswapHost,
    this._labelClaim,
  }) : _repository = ArkRepositoryImpl(client);

  RunArkBackgroundUsecase get _renew => RunArkBackgroundUsecase(
    SynchronizeArkUsecase(_repository),
    UpdateArkExpiryWarningUsecase(reminders),
  );

  RunArkAutoswapUsecase? get _autoswap => switch (_autoswapHost) {
    final host? => RunArkAutoswapUsecase(
      host.autoswap,
      host.destination,
      ReadArkUsecase(_repository),
      SynchronizeArkUsecase(_repository),
      QuoteArkOperationUsecase(_repository, host.preferences),
      ConfirmArkOperationUsecase(_repository, host.preferences),
      freshArkOperationId,
    ),
    null => null,
  };

  /// Delivery, then autoswap, then renewal, then exits. Autoswap comes before renewal so that nothing is renewed, at a cost, just before it leaves Ark. The exit pass reads the observation
  /// renewal just refreshed. Expiry payouts are swept last: the renewal pass is what records them. Each lane runs whatever the others returned; the first failure is reported.
  Future<Result<void, ArkFailure>> runForeground(ArkAccountId account) async {
    final delivery = await RunArkSavedClaimsUsecase(
      _repository,
      budget,
    ).execute(account);
    final autoswap = _autoswap;
    final swapped = await autoswap?.execute(account);
    // Another sync may be running, such as the one home starts: a pass given up now would only come back with the next resume.
    final renewal = await waitWhileArkBusy(() => _renew.execute(account));
    // The renewal pass is what observes the transfer's transaction.
    final settled = await autoswap?.settle(account);
    final exits = await runExits(account);
    final payouts = await _sweepPayouts(account);
    if (delivery is Err) return delivery;
    if (renewal is Err) return renewal;
    if (exits is Err) return exits;
    if (payouts is Err) return payouts;
    if (swapped case Err(:final failure)) return Err(failure);
    if (settled case Err(:final failure)) return Err(failure);
    return const Ok(null);
  }

  // How many completed payouts the last sweep of this session looked at.
  int _sweptPayouts = 0;

  /// Sweeps the payouts [snapshot] shows completed since the last sweep, for a pass that keeps an open app up to date. Asks nothing when there is no new one.
  Future<Result<void, ArkFailure>> sweepNewPayouts(
    ArkAccountId account,
    ArkSnapshot snapshot,
  ) async {
    final paid = snapshot.vtxos
        .where((v) => v.payout == ArkExpiryPayout.paid)
        .length;
    if (paid == _sweptPayouts) return const Ok(null);
    final swept = await _sweepPayouts(account);
    if (swept is Ok) _sweptPayouts = paid;
    return swept;
  }

  Future<Result<void, ArkFailure>> _sweepPayouts(ArkAccountId account) async {
    final destination = _payoutDestination;
    if (destination == null) return const Ok(null);
    final swept = await SweepArkExpiryPayoutsUsecase(
      _repository,
      budget,
      destination,
    ).execute(account);
    // The wallet it arrives in does not look for payments by itself while the app stays open.
    if (swept case Ok(value: _?)) await _exitFees?.synchronize(account);
    return switch (swept) {
      Ok() => const Ok(null),
      Err(:final failure) => Err(failure),
    };
  }

  /// Moves started exits forward, then claims the finished ones, within what
  /// the user authorized when starting them. Foreground only.
  Future<Result<void, ArkFailure>> runExits(ArkAccountId account) async {
    // Nothing to do until Ark is turned on.
    if (await accounts.list() case Ok(:final value)
        when !value.any((config) => config.id == account)) {
      return const Ok(null);
    }
    final progress = await ProgressArkExitsUsecase(
      _repository,
      budget,
      fees: _exitFees,
      funding: _exitFunding,
    ).execute(account);
    final claims = await ClaimArkExitsUsecase(
      _repository,
      budget,
    ).execute(account);
    if (claims case Ok(:final value)) {
      // The wallet the funds arrive in only shows a payment received: say where it comes from. Best effort, the claim is sent.
      for (final operation in value) {
        if (operation.claimRecovery case final claim?) {
          await _labelClaim?.call(account, claim.txid);
        }
      }
      if (value.isNotEmpty) await _exitFees?.synchronize(account);
    }
    if (progress case Err(:final failure)) return Err(failure);
    return switch (claims) {
      Ok() => const Ok(null),
      Err(:final failure) => Err(failure),
    };
  }

  BackgroundTaskHandler backgroundHandler() => arkRenewalHandler(
    usecase: RunArkBackgroundTaskUsecase(
      accounts,
      budget,
      RunArkSavedClaimsUsecase(_repository, budget),
      _renew,
    ),
  );
}

/// Schedule only from an authoritative registry observation. A failed read
/// must leave an existing safety schedule in place.
Future<Result<void, ArkFailure>> scheduleArkMaintenance({
  required ArkAccountRegistryRepository accounts,
  required BackgroundTaskDispatcher dispatcher,
  BackgroundTaskSchedulerPort? scheduler,
}) async {
  switch (await accounts.list()) {
    case Err(:final failure):
      return Err(failure);
    case Ok(:final value):
      try {
        await applyArkRenewalSchedule(
          dispatcher: dispatcher,
          renewalRequired: value.isNotEmpty,
          scheduler: scheduler,
        );
        return const Ok(null);
      } on Exception {
        return const Err(ArkServiceUnavailableFailure());
      }
  }
}
