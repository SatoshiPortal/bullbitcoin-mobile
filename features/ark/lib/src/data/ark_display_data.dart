import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ark/ark_ui_setup.dart';
import 'package:bull_ark/bull_ark.dart'
    show
        ArkFailure,
        ArkFeatureStorageFailure,
        ArkServiceUnavailableFailure,
        ArkAccountRecoveryFailure;
import 'package:bull_pricer/bull_pricer.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/protocol.dart'
    show WalletLifecycleToken, WalletRevisionProtocol;
import 'package:sync/setup.dart'
    show SyncSetup, WalletLifecycle, WalletRevisionState;
import 'package:sync/sync.dart';

typedef ArkDisplayWalletOpen = ({Wallet wallet, SyncFailure? hydrationFailure});

/// Explicit local hydration for the host composition. A warm display uses
/// the existing publication without trying to acquire a native read lease.
Future<Result<ArkDisplayWalletOpen, SyncFailure>> openArkDisplayWallet(
  Sync runtime,
  WalletKey key,
) async {
  switch (await runtime.wallet(key)) {
    case Err(:final failure):
      return Err(failure);
    case Ok(value: final wallet):
      // Preserve the handle even if a cold attempt fails. A publication
      // installed later can wake the display without a new revision event.
      final failure = wallet.snapshot != null
          ? null
          : switch (await wallet.load()) {
              Ok() => null,
              Err(:final failure) => failure,
            };
      return Ok((wallet: wallet, hydrationFailure: failure));
  }
}

/// Observations only: no coin selection, address allocation or funding writes.
final class WalletArkDisplayData implements ArkDisplayDataPort {
  final Sync _runtime;
  final Future<Result<ArkDisplayWalletOpen, SyncFailure>> Function(WalletKey)
  _openWallet;
  final ArkAccountId _account;
  final Future<Result<String, ArkFailure>> Function(ArkAccountId)
  _selectedSource;
  final Future<String> Function() _currency;
  final Future<ArkSourceWalletName?> Function(String walletId) _walletName;
  final IndexPriceReader _price;
  final bool Function() _isActive;
  final _pending = <Future<Result<ArkDisplayData, ArkFailure>>>{};
  final _changes = StreamController<void>.broadcast();
  late final StreamSubscription<String> _currencySubscription;
  late final StreamSubscription<WalletRevisionState> _sourceSubscription;
  StreamSubscription<WalletSnapshot?>? _publicationSubscription;
  WalletLifecycleToken? _publicationLifecycle;
  int _readSequence = 0;
  String? _walletId;
  bool _closed = false;

  WalletArkDisplayData({
    required this._runtime,
    required this._openWallet,
    required this._account,
    required Stream<String> currencyChanges,
    required this._selectedSource,
    required this._currency,
    required this._walletName,
    required this._isActive,
    this._price = _readIndexPrice,
  }) {
    _currencySubscription = currencyChanges.listen((_) {
      if (_live) _changes.add(null);
    });
    _sourceSubscription = _runtime.revisionStates.listen((revision) {
      if (_live &&
          revision.stamp.key.id == _walletId &&
          revision.stamp.key.network == _account.network) {
        _changes.add(null);
      }
    });
  }

  @override
  Stream<void> changes(ArkAccountId account) =>
      account == _account ? _changes.stream : const Stream.empty();

  @override
  Future<Result<ArkDisplayData, ArkFailure>> read(ArkAccountId account) {
    if (account != _account) {
      return Future.value(const Err(ArkAccountRecoveryFailure()));
    }
    if (!_live) return Future.value(const Err(ArkServiceUnavailableFailure()));
    final pending = _read(account, ++_readSequence);
    _pending.add(pending);
    return pending.whenComplete(() => _pending.remove(pending));
  }

  bool get _live => !_closed && _isActive();

  Future<void> _cancelPublication() async {
    final subscription = _publicationSubscription;
    _publicationSubscription = null;
    _publicationLifecycle = null;
    await subscription?.cancel();
  }

  void _selectSource(String? id, int sequence) {
    if (sequence != _readSequence || id == _walletId) return;
    _walletId = id;
    unawaited(_cancelPublication());
  }

  void _observePublication(
    Wallet wallet,
    WalletSnapshot? captured,
    int sequence,
  ) {
    if (sequence != _readSequence ||
        _walletId != wallet.key.id ||
        _publicationLifecycle == wallet.revision.lifecycle) {
      return;
    }
    unawaited(_cancelPublication());
    _publicationLifecycle = wallet.revision.lifecycle;
    // Drop only the replay of the publication this explicit read captured.
    // A replacement before the first delivery must invalidate the read too.
    var first = true;
    var replay = captured;
    late final StreamSubscription<WalletSnapshot?> subscription;
    subscription = wallet.snapshots.listen(
      (snapshot) {
        if (!identical(_publicationSubscription, subscription)) return;
        if (!_live) {
          unawaited(_cancelPublication());
          return;
        }
        final alreadyRead = first && identical(replay, snapshot);
        first = false;
        replay = null;
        if (!alreadyRead) _changes.add(null);
      },
      onDone: () {
        if (identical(_publicationSubscription, subscription)) {
          _publicationSubscription = null;
          _publicationLifecycle = null;
        }
      },
    );
    _publicationSubscription = subscription;
  }

  Future<void> close() async {
    _closed = true;
    await Future.wait([
      _currencySubscription.cancel(),
      _sourceSubscription.cancel(),
      _cancelPublication(),
    ]);
    await Future.wait(_pending);
    await _changes.close();
  }

  Future<Result<ArkDisplayData, ArkFailure>> _read(
    ArkAccountId account,
    int sequence,
  ) async {
    try {
      final selected = await _selectedSource(account);
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      if (selected case Err(:final failure)) {
        _selectSource(null, sequence);
        return Err(failure);
      }
      final id = (selected as Ok<String, ArkFailure>).value;
      _selectSource(id, sequence);
      final key = WalletKey(id: id, network: account.network);
      final result = await _openWallet(key);
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      if (result case Err()) return const Err(ArkFeatureStorageFailure());
      final (wallet: handle, :hydrationFailure) =
          (result as Ok<ArkDisplayWalletOpen, SyncFailure>).value;
      if (handle.key != key) {
        return const Err(ArkFeatureStorageFailure());
      }
      if (hydrationFailure != null) {
        _observePublication(handle, null, sequence);
        return const Err(ArkFeatureStorageFailure());
      }
      // Metadata can invalidate this display read while a refresh is still
      // pending. It does not attest the publication or authorize spending.
      final before = await _runtime.readRevision(key);
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      final snapshot = handle.snapshot;
      _observePublication(handle, snapshot, sequence);
      final reservations = await _runtime.readReservedOutpointsForDisplay();
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      if (reservations case Err()) return const Err(ArkFeatureStorageFailure());
      final code = await _currency();
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      final currency = SupportedCurrency.tryFromCode(code);
      BitcoinPrice? price;
      if (currency != null) {
        final result = await _price(
          network: account.network,
          currency: currency,
        );
        if (result case Ok(:final value) when value.currency == currency) {
          if (await _currency() == code) price = value;
        }
      }
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      // A missing name only falls back to a generic label in the review.
      final name = await _walletName(id);
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      if (price != null && await _currency() != code) price = null;
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      final stillSelected = await _selectedSource(account);
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      if (stillSelected case Err(:final failure)) {
        _selectSource(null, sequence);
        return Err(failure);
      }
      final currentSource = (stillSelected as Ok<String, ArkFailure>).value;
      if (currentSource != id) {
        _selectSource(currentSource, sequence);
        return const Err(ArkFeatureStorageFailure());
      }
      // A metadata commit need not have reached the wallet's publication
      // yet. Fence after the last asynchronous source lookup.
      final current = await _runtime.readRevision(key);
      if (!_live) return const Err(ArkServiceUnavailableFailure());
      Sats? available;
      if ((before, current, reservations)
          case (
            Ok(value: final start),
            Ok(value: final end),
            Ok(value: final held?),
          )
          when start.stamp.lifecycle == handle.revision.lifecycle &&
              start.lifecycle == WalletLifecycle.active &&
              !start.syncFailed &&
              identical(snapshot, handle.snapshot)) {
        available = availableArkSourceBalance(
          snapshot: snapshot,
          stamp: start.stamp,
          revision: end,
          reservations: held,
        );
      }
      return Ok(
        ArkDisplayData(
          account: account,
          walletId: id,
          available: available,
          price: price,
          walletName: name,
        ),
      );
    } on Exception {
      return const Err(ArkFeatureStorageFailure());
    }
  }
}

Future<Result<BitcoinPrice, PricerFailure>> _readIndexPrice({
  required BitcoinNetwork network,
  required SupportedCurrency currency,
}) => Pricer.getIndexPrice(network: network, currency: currency);

/// An incoherent observation is unknown, never a guessed maximum. Protected
/// coins are left out of the amount rather than hiding it.
@visibleForTesting
Sats? availableArkSourceBalance({
  required WalletSnapshot? snapshot,
  required WalletRevision stamp,
  required WalletRevisionState revision,
  required Set<Outpoint> reservations,
}) {
  final coins = snapshot?.coins;
  final value = snapshot?.balances;
  if (coins == null ||
      value == null ||
      revision.stamp != stamp ||
      revision.lifecycle != WalletLifecycle.active ||
      revision.syncFailed ||
      value.spendableSat < BigInt.zero) {
    return null;
  }
  // A coin a pending Board holds, or the user froze, cannot fund this Board,
  // but the rest of the wallet still can: the native balance knows neither,
  // so they come off it. A held coin outside the trusted balance only makes
  // the amount shown smaller, never larger.
  var protected = BigInt.zero;
  for (final coin in coins.all) {
    if (coin.frozen || reservations.contains(coin.outpoint)) {
      protected += coin.amountSat;
    }
  }
  final free = value.spendableSat - protected;
  return Sats(free < BigInt.zero ? BigInt.zero : free);
}
