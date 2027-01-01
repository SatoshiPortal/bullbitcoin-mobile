import 'dart:typed_data';

import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

/// Scripted fake at the real package boundary, for feature usecase/UI tests.
final class FakeArkClient implements ArkClient {
  final List<String> calls = [];
  final List<Object> arguments = [];
  late Result<ArkSnapshot, ArkWalletFailure> snapshot;
  late Result<ArkPassOutcome, ArkWalletFailure> pass;
  late Result<ArkQuote, ArkWalletFailure> quoted;
  late Result<ArkOperation, ArkWalletFailure> submitted;
  late Result<ArkReceiveDestination, ArkWalletFailure> destination;
  Result<ArkIdentity, ArkWalletFailure> walletIdentity = const Err(
    ArkUnavailableFailure(),
  );
  Result<String, ArkWalletFailure> signature = const Err(
    ArkUnavailableFailure(),
  );
  Result<DateTime, ArkWalletFailure> nextRoundStart = const Err(
    ArkUnavailableFailure(),
  );
  Stream<Result<ArkSnapshot, ArkWalletFailure>> changes = const Stream.empty();
  Result<List<ArkOperation>, ArkWalletFailure> claimed = const Ok([]);
  Result<ArkExitFees, ArkWalletFailure> progressed = Ok(ArkExitFees.none);
  Result<bool, ArkWalletFailure> paid = const Ok(true);

  /// What a sweep returns; when [sweepFindsPayout], after asking for a destination.
  Result<String?, ArkWalletFailure> swept = const Ok(null);
  bool sweepFindsPayout = false;
  String? sweepDestination;
  @override
  Future<Result<String?, ArkWalletFailure>> sweepExpiryPayouts(
    ArkAccountId account, {
    required Future<String?> Function() destination,
  }) async {
    calls.add('sweepExpiryPayouts');
    arguments.add(account);
    if (!sweepFindsPayout) return swept;
    sweepDestination = await destination();
    return sweepDestination == null ? const Ok(null) : swept;
  }

  @override
  Future<Result<ArkExitFees, ArkWalletFailure>> progressStartedExits(
    ArkAccountId account,
  ) async {
    calls.add('progressStartedExits');
    arguments.add(account);
    return progressed;
  }

  @override
  Future<Result<bool, ArkWalletFailure>> payExitFee(
    ArkAccountId account,
    ArkExitFee fee, {
    required Uint8List child,
    required Sats cost,
  }) async {
    calls.add('payExitFee');
    arguments.add(fee);
    return paid;
  }

  @override
  Future<Result<void, ArkWalletFailure>> acceptExitFees(
    ArkAccountId account,
    Sats total,
  ) async {
    calls.add('acceptExitFees');
    arguments.add(total);
    return const Ok(null);
  }

  @override
  Future<Result<List<ArkOperation>, ArkWalletFailure>> claimAuthorized(
    ArkAccountId account,
  ) async {
    calls.add('claimAuthorized');
    arguments.add(account);
    return claimed;
  }

  @override
  Future<Result<ArkSnapshot, ArkWalletFailure>> create(
    ArkAccountConfig config,
  ) async {
    calls.add('create');
    arguments.add(config);
    return snapshot;
  }

  @override
  Future<Result<ArkSnapshot, ArkWalletFailure>> read(
    ArkAccountId account,
  ) async {
    calls.add('read');
    arguments.add(account);
    return snapshot;
  }

  @override
  Stream<Result<ArkSnapshot, ArkWalletFailure>> watch(ArkAccountId account) {
    arguments.add(account);
    return changes;
  }

  @override
  Future<Result<ArkPassOutcome, ArkWalletFailure>> synchronize(
    ArkAccountId account, {
    required bool renew,
  }) async {
    calls.add(renew ? 'renew' : 'sync');
    arguments.add((account, renew));
    return pass;
  }

  @override
  Future<Result<ArkQuote, ArkWalletFailure>> quote(
    ArkAccountId account,
    ArkQuoteRequest request,
  ) async {
    calls.add('quote');
    arguments.add((account, request));
    return quoted;
  }

  @override
  Future<Result<ArkOperation, ArkWalletFailure>> submit(
    ArkAccountId account,
    ArkSubmission submission,
  ) async {
    calls.add('submit');
    arguments.add((account, submission));
    return submitted;
  }

  @override
  Future<Result<ArkReceiveDestination, ArkWalletFailure>> receive(
    ArkAccountId account,
    ArkReceiveRequest request,
  ) async {
    calls.add('receive');
    arguments.add((account, request));
    return destination;
  }

  @override
  Future<Result<DateTime, ArkWalletFailure>> nextRound(
    ArkAccountId account,
  ) async {
    calls.add('next-round');
    arguments.add(account);
    return nextRoundStart;
  }

  @override
  Future<Result<ArkIdentity, ArkWalletFailure>> identity(
    ArkAccountId account,
  ) async {
    calls.add('identity');
    arguments.add(account);
    return walletIdentity;
  }

  @override
  Future<Result<String, ArkWalletFailure>> signMessage(
    ArkAccountId account,
    String message,
  ) async {
    calls.add('sign-message');
    arguments.add((account, message));
    return signature;
  }

  @override
  Future<void> close() async {
    calls.add('close');
  }
}
