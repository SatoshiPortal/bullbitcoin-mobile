import 'dart:math';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:hashcover/hashcover.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'post_apocalypse_backup_source.dart';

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

/// Prepares a Post-Apocalypse SHRINCS payment, securing stateful counters
/// through Data backup and falling back to stateless when backup confirmation
/// or counter holding cannot be verified.
final class PostApocalypseStatefulSigning {
  final Future<Result<BackupHashcoverState?, BackupMetadataFailure>> Function(
    BitcoinNetwork,
  )
  read;
  final Future<Result<void, BackupMetadataFailure>> Function(
    BitcoinNetwork,
    BackupHashcoverState,
  )
  confirm;
  final PostApocalypseBackupSource source;

  const PostApocalypseStatefulSigning({
    required this.read,
    required this.confirm,
    required this.source,
  });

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

  /// Returns whether a stateful spend can currently be prepared without
  /// reserving counters or writing Data backup.
  Future<bool> canSignStateful({
    required BitcoinNetwork network,
    required HashcoverWallet wallet,
  }) async {
    try {
      return await _prepareStatefulCounter(network: network, wallet: wallet) !=
          null;
    } on Exception {
      return false;
    }
  }

  Future<({String key, String holderId})?> _prepareStatefulCounter({
    required BitcoinNetwork network,
    required HashcoverWallet wallet,
  }) async {
    final BackupHashcoverState? backup;
    switch (await read(network)) {
      case Err():
        return null;
      case Ok(:final value):
        backup = value;
    }

    final key = await wallet.shrincsPublicKeyHex();
    final holderId = await source.phoneId();
    final matchedBackup = backup != null && backup.key == key ? backup : null;
    if (matchedBackup != null && matchedBackup.holder != holderId) {
      return null;
    }

    var counterState = await wallet.counterState();
    if (counterState is CounterState_Unknown) {
      final highest = await wallet.highestUsedCounter();
      final chain = highest == null ? 0 : highest.toInt() + 1 + 4;
      final backupNext = matchedBackup?.nextCounter ?? 0;
      final stored = await source.stored(network);
      final storedNext = stored != null && stored.key == key
          ? stored.nextCounter
          : 0;
      final target = max(chain, max(backupNext, storedNext));
      counterState = await wallet.resumeCounter(next: BigInt.from(target));
    } else if (matchedBackup != null) {
      counterState = await wallet.resumeCounter(
        next: BigInt.from(matchedBackup.nextCounter),
      );
    }

    final capacity = await wallet.statefulCapacity();
    final hasCounter = switch (counterState) {
      CounterState_Next(:final field0) => field0 < capacity,
      CounterState_Unknown() || CounterState_Exhausted() => false,
    };
    if (!hasCounter) return null;
    return (key: key, holderId: holderId);
  }

  Future<PostQuantumSpend?> _tryStateful({
    required BitcoinNetwork network,
    required HashcoverWallet wallet,
    required String address,
    required BigInt? amountSat,
    required BigInt feeRateSatPerVb,
  }) async {
    try {
      final ready = await _prepareStatefulCounter(
        network: network,
        wallet: wallet,
      );
      if (ready == null) return null;
      final (:key, :holderId) = ready;

      final prepared = await wallet.prepareSend(
        address: address,
        amountSat: amountSat,
        feeRateSatPerVb: feeRateSatPerVb,
        path: SpendPath.stateful,
      );
      final reservation = await wallet.reserveCounters(prepared: prepared);

      final state = await source.current(network);
      if (state == null || state.key != key) return null;
      if (await confirm(network, state) case Err()) return null;

      final verified = await read(network);
      switch (verified) {
        case Err():
          return null;
        case Ok(value: null):
          return null;
        case Ok(value: final remote?):
          if (remote.key != key ||
              remote.holder != holderId ||
              remote.nextCounter < state.nextCounter) {
            return null;
          }
      }

      return PostQuantumSpend(
        prepared: prepared,
        reservation: reservation,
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
