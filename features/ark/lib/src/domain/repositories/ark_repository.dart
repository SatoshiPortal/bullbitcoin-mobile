import 'dart:typed_data';

import 'package:ark/ark.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../ark_failure.dart';

abstract interface class ArkRepository {
  @useResult
  Future<Result<ArkSnapshot, ArkFailure>> create(ArkAccountConfig config);
  @useResult
  Future<Result<ArkSnapshot, ArkFailure>> read(ArkAccountId account);
  Stream<Result<ArkSnapshot, ArkFailure>> watch(ArkAccountId account);
  @useResult
  Future<Result<ArkPassOutcome, ArkFailure>> synchronize(
    ArkAccountId account, {
    required bool renew,
  });
  @useResult
  Future<Result<ArkQuote, ArkFailure>> quote(
    ArkAccountId account,
    ArkQuoteRequest request,
  );
  @useResult
  Future<Result<ArkOperation, ArkFailure>> submit(
    ArkAccountId account,
    ArkSubmission submission,
  );

  /// Broadcasts what exits in progress can send; the fees they wait for.
  @useResult
  Future<Result<ArkExitFees, ArkFailure>> progressStartedExits(
    ArkAccountId account,
  );

  /// Broadcasts an exit transaction with the signed [child] paying its [fee].
  @useResult
  Future<Result<bool, ArkFailure>> payExitFee(
    ArkAccountId account,
    ArkExitFee fee, {
    required Uint8List child,
    required Sats cost,
  });

  /// Records that the user accepts [total] as the fees of the exits under way.
  @useResult
  Future<Result<void, ArkFailure>> acceptExitFees(
    ArkAccountId account,
    Sats total,
  );

  /// Claims claimable exits within the authority recorded when each started.
  @useResult
  Future<Result<List<ArkOperation>, ArkFailure>> claimAuthorized(
    ArkAccountId account,
  );

  /// Sends on the expiry payouts paid to the account's own reserve, to the address [destination] gives when one is found. The txid sent on this pass, or null.
  @useResult
  Future<Result<String?, ArkFailure>> sweepExpiryPayouts(
    ArkAccountId account, {
    required Future<String?> Function() destination,
  });
  @useResult
  Future<Result<ArkReceiveDestination, ArkFailure>> receive(
    ArkAccountId account,
    ArkReceiveRequest request,
  );
  @useResult
  Future<Result<DateTime, ArkFailure>> nextRound(ArkAccountId account);
  @useResult
  Future<Result<ArkIdentity, ArkFailure>> identity(ArkAccountId account);
  @useResult
  Future<Result<String, ArkFailure>> signMessage(
    ArkAccountId account,
    String message,
  );
}
