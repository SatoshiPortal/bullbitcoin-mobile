import 'package:hashcover/hashcover.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'data/post_apocalypse_storage.dart';

/// Failure wrapping a [HashcoverError] from a stateless prepare attempt.
final class PostApocalypseHashcoverFailure extends Failure {
  final HashcoverError cause;

  PostApocalypseHashcoverFailure(this.cause) : super(cause.field0);
}

/// Prepared Post-Quantum transaction ready for signing via the secrets package.
final class PostQuantumSpend {
  final PreparedSend prepared;
  final CounterReservation? reservation;
  final bool stateful;

  const PostQuantumSpend({
    required this.prepared,
    this.reservation,
    required this.stateful,
  });
}

/// Prepares a Post-Apocalypse SHRINCS payment, signing statefully only with a counter started on this phone unless another phone is seen signing ahead of it, and falling back to stateless otherwise.
final class PostApocalypseStatefulSigning {
  final PostApocalypsePreferencesRepository _prefs;

  PostApocalypseStatefulSigning({PostApocalypsePreferencesRepository? prefs})
    : _prefs = prefs ?? PostApocalypsePreferencesRepository();

  @useResult
  Future<Result<PostQuantumSpend, PostApocalypseHashcoverFailure>> prepare({
    required BitcoinNetwork network,
    required HashcoverWallet wallet,
    required String address,
    required BigInt? amountSat,
    required BigInt feeRateSatPerVb,
  }) async {
    final stateful = await _tryStateful(
      network: network,
      wallet: wallet,
      address: address,
      amountSat: amountSat,
      feeRateSatPerVb: feeRateSatPerVb,
    );
    if (stateful != null) return Ok(stateful);
    return _prepareStateless(
      wallet: wallet,
      address: address,
      amountSat: amountSat,
      feeRateSatPerVb: feeRateSatPerVb,
    );
  }

  /// Returns whether a stateful spend can currently be prepared without resuming or reserving counters, persisting the tripwire flag if another phone signed ahead of this one.
  Future<bool> canSignStateful({
    required BitcoinNetwork network,
    required HashcoverWallet wallet,
  }) async {
    try {
      return await _canUseStateful(network: network, wallet: wallet);
    } on Exception {
      return false;
    }
  }

  Future<bool> _canUseStateful({
    required BitcoinNetwork network,
    required HashcoverWallet wallet,
  }) async {
    final key = await wallet.shrincsPublicKeyHex();
    if (await _prefs.readOtherPhoneSigned(network, key)) return false;

    final BigInt next;
    switch (await wallet.counterState()) {
      case CounterState_Next(:final field0):
        next = field0;
      case CounterState_Unknown() || CounterState_Exhausted():
        return false;
    }

    if (next >= await wallet.statefulCapacity()) return false;

    final highest = await wallet.highestUsedCounter();
    if (highest != null && highest >= next) {
      await _prefs.saveOtherPhoneSigned(network, key);
      return false;
    }
    return true;
  }

  /// Reserves counters for a stateful [prepared] send right before signing, returning null when stateful signing is disallowed or reservation fails.
  Future<CounterReservation?> reserve({
    required BitcoinNetwork network,
    required HashcoverWallet wallet,
    required PreparedSend prepared,
  }) async {
    try {
      if (!await _canUseStateful(network: network, wallet: wallet)) {
        return null;
      }
      return await wallet.reserveCounters(prepared: prepared);
    } on Exception {
      return null;
    }
  }

  Future<PostQuantumSpend?> _tryStateful({
    required BitcoinNetwork network,
    required HashcoverWallet wallet,
    required String address,
    required BigInt? amountSat,
    required BigInt feeRateSatPerVb,
  }) async {
    try {
      if (!await _canUseStateful(network: network, wallet: wallet)) {
        return null;
      }
      final prepared = await wallet.prepareSend(
        address: address,
        amountSat: amountSat,
        feeRateSatPerVb: feeRateSatPerVb,
        path: SpendPath.stateful,
      );
      return PostQuantumSpend(
        prepared: prepared,
        reservation: null,
        stateful: true,
      );
    } on Exception {
      return null;
    }
  }

  Future<Result<PostQuantumSpend, PostApocalypseHashcoverFailure>>
  _prepareStateless({
    required HashcoverWallet wallet,
    required String address,
    required BigInt? amountSat,
    required BigInt feeRateSatPerVb,
  }) async {
    try {
      final prepared = await wallet.prepareSend(
        address: address,
        amountSat: amountSat,
        feeRateSatPerVb: feeRateSatPerVb,
        path: SpendPath.stateless,
      );
      return Ok(PostQuantumSpend(prepared: prepared, stateful: false));
    } on HashcoverError catch (e) {
      return Err(PostApocalypseHashcoverFailure(e));
    }
  }
}
