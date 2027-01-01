import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../../ark.dart';

abstract interface class ArkClient {
  @useResult
  Future<Result<ArkSnapshot, ArkWalletFailure>> create(ArkAccountConfig config);
  @useResult
  Future<Result<ArkSnapshot, ArkWalletFailure>> read(ArkAccountId account);
  Stream<Result<ArkSnapshot, ArkWalletFailure>> watch(ArkAccountId account);
  @useResult
  Future<Result<ArkPassOutcome, ArkWalletFailure>> synchronize(
    ArkAccountId account, {
    required bool renew,
  });
  @useResult
  Future<Result<ArkQuote, ArkWalletFailure>> quote(
    ArkAccountId account,
    ArkQuoteRequest request,
  );
  @useResult
  Future<Result<ArkOperation, ArkWalletFailure>> submit(
    ArkAccountId account,
    ArkSubmission submission,
  );

  /// Broadcasts what every exit in progress can send, and returns the fees
  /// they wait for: another wallet pays each with [payExitFee].
  /// Foreground only.
  @useResult
  Future<Result<ArkExitFees, ArkWalletFailure>> progressStartedExits(
    ArkAccountId account,
  );

  /// Broadcasts the exit transaction of [fee] together with [child], the
  /// signed transaction that pays for it. False when a coin of [child] was
  /// already spent: nothing was sent and another child can pay. After a
  /// failure [child] may still have been sent; paying again is safe, as every
  /// child spends the same anchor. [cost], the fee [child] pays, counts toward
  /// what the user accepted. Foreground only.
  @useResult
  Future<Result<bool, ArkWalletFailure>> payExitFee(
    ArkAccountId account,
    ArkExitFee fee, {
    required Uint8List child,
    required Sats cost,
  });

  /// Records that the user accepts [total] as the fees of the exits under
  /// way. Never lowers what they accepted before. Foreground only.
  @useResult
  Future<Result<void, ArkWalletFailure>> acceptExitFees(
    ArkAccountId account,
    Sats total,
  );

  /// Claims every claimable exit within what the user authorized when they
  /// started it: its destination and the fee ceiling left. A claim whose fee
  /// is above that ceiling is not made; it stays for a manual review.
  /// Foreground only. Returns the claims admitted on this pass.
  @useResult
  Future<Result<List<ArkOperation>, ArkWalletFailure>> claimAuthorized(
    ArkAccountId account,
  );

  /// Sends on the expiry payouts the server paid to this account's own reserve, in one transaction, to the address [destination] gives. [destination] is only asked once a payout is seen on-chain, and its address is kept while a sweep to it has not reached the chain. A payout the fee would consume, or one not yet as deep as the server's own "paid", stays for a later pass. Nothing else in the reserve is spent. Foreground only. Returns the txid of the sweep sent on this pass, or null.
  @useResult
  Future<Result<String?, ArkWalletFailure>> sweepExpiryPayouts(
    ArkAccountId account, {
    required Future<String?> Function() destination,
  });
  @useResult
  Future<Result<ArkReceiveDestination, ArkWalletFailure>> receive(
    ArkAccountId account,
    ArkReceiveRequest request,
  );

  /// When the server schedules its next round. Foreground only: it is a live
  /// server request and nothing in the background needs it.
  @useResult
  Future<Result<DateTime, ArkWalletFailure>> nextRound(ArkAccountId account);

  /// What a service that pays [account] registers it under. Foreground only.
  @useResult
  Future<Result<ArkIdentity, ArkWalletFailure>> identity(ArkAccountId account);

  /// [message] signed with the key of the Ark address of [identity], in hex.
  /// Foreground only.
  @useResult
  Future<Result<String, ArkWalletFailure>> signMessage(
    ArkAccountId account,
    String message,
  );
  Future<void> close();
}
