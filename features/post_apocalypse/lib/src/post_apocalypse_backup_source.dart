import 'dart:async';
import 'dart:math';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:hashcover/hashcover.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'data/post_apocalypse_storage.dart';
import 'domain/post_apocalypse_failure.dart';

/// Typed exception surfaced to Data backup when activated SHRINCS state
/// cannot be read.
final class PostApocalypseBackupException implements Exception {
  final PostApocalypseFailure failure;

  const PostApocalypseBackupException(this.failure);

  @override
  String toString() => 'PostApocalypseBackupException(${failure.runtimeType})';
}

/// Exposes and restores SHRINCS stateful counter state for Data backup.
final class PostApocalypseBackupSource implements BackupHashcoverSource {
  final PostApocalypsePreferencesRepository _prefs;
  final HashcoverWalletRepository _wallets;
  final Random _random;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  Future<void> _chain = Future<void>.value();

  PostApocalypseBackupSource({
    required this._prefs,
    required this._wallets,
    @visibleForTesting Random? random,
  }) : _random = random ?? Random.secure();

  @override
  Stream<void> get changes => _changes.stream;

  /// Notifies listeners that local SHRINCS backup state changed.
  void notifyChanged() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Future<BackupHashcoverState?> current(BitcoinNetwork network) =>
      _serialized(() => _current(network));

  @override
  Future<void> restore(BitcoinNetwork network, BackupHashcoverState state) =>
      _serialized(() => _restore(network, state));

  Future<T> _serialized<T>(Future<T> Function() action) {
    final next = _chain.then((_) => action());
    _chain = next.then((_) {}, onError: (_, _) {});
    return next;
  }

  static HashcoverNetwork? _hashcoverNetwork(BitcoinNetwork network) =>
      switch (network) {
        BitcoinNetwork.regtest => HashcoverNetwork.regtest,
        BitcoinNetwork.mainnet ||
        BitcoinNetwork.testnet ||
        BitcoinNetwork.signet => null,
      };

  Future<BackupHashcoverState?> _current(BitcoinNetwork network) async {
    final stored = await _prefs.readBackupState(network);
    final hc = _hashcoverNetwork(network);
    if (hc == null) return stored;

    final fpRes = await _prefs.readFingerprint(network);
    final Fingerprint? fp;
    switch (fpRes) {
      case Err(:final failure):
        throw PostApocalypseBackupException(failure);
      case Ok(:final value):
        fp = value;
    }
    if (fp == null) return stored;

    final opened = await _wallets.open(network, hc, fp);
    final HashcoverWallet wallet;
    switch (opened) {
      case Err(:final failure):
        throw PostApocalypseBackupException(failure);
      case Ok(:final value):
        wallet = value;
    }

    final key = await wallet.shrincsPublicKeyHex();
    final capacity = (await wallet.statefulCapacity()).toInt();
    final counterState = await wallet.counterState();
    final walletNext = switch (counterState) {
      CounterState_Unknown() => 0,
      CounterState_Next(:final field0) => field0.toInt(),
      CounterState_Exhausted() => capacity,
    };

    if (stored != null && stored.key == key) {
      return BackupHashcoverState(
        key: key,
        nextCounter: max(walletNext, stored.nextCounter),
        holder: stored.holder,
      );
    }
    return BackupHashcoverState(
      key: key,
      nextCounter: walletNext,
      holder: await _prefs.readOrCreateHolderId(_random),
    );
  }

  Future<void> _restore(
    BitcoinNetwork network,
    BackupHashcoverState state,
  ) async {
    final stored = await _prefs.readBackupState(network);
    final int next;
    final BackupHashcoverState updated;
    if (stored != null && stored.key == state.key) {
      next = max(stored.nextCounter, state.nextCounter);
      updated = BackupHashcoverState(
        key: state.key,
        nextCounter: next,
        holder: state.holder,
      );
    } else {
      next = state.nextCounter;
      updated = state;
    }
    await _prefs.saveBackupState(network, updated);

    final wallet = await _openWalletIfPresent(network);
    if (wallet != null && await wallet.shrincsPublicKeyHex() == state.key) {
      await wallet.resumeCounter(next: BigInt.from(next));
    }
    notifyChanged();
  }

  Future<HashcoverWallet?> _openWalletIfPresent(BitcoinNetwork network) async {
    if (_wallets.opened(network) case final existing?) return existing;
    final hc = _hashcoverNetwork(network);
    if (hc == null) return null;
    final fpRes = await _prefs.readFingerprint(network);
    if (fpRes case Ok(value: final fp?)) {
      final opened = await _wallets.open(network, hc, fp);
      if (opened case Ok(:final value)) return value;
    }
    return null;
  }

  @internal
  void dispose() {
    unawaited(_changes.close());
  }
}
