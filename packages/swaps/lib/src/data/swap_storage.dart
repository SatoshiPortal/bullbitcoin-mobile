import 'dart:async';
import 'dart:convert';

import 'package:secrets/secrets.dart';
import 'package:primitives/primitives.dart';

import 'package:rust_bindings/boltz.dart' hide Network;
import 'package:swaps/src/data/models/boltz_network.dart';
import 'package:swaps/src/log.dart';

import 'package:swaps/src/data/models/swap_master_key_model.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/util.dart';
import 'package:synchronized/synchronized.dart';

/// Key prefixes are wire format for existing installs — they must never
/// change. `swapKeyIndex` deliberately differs from the historical
/// `swap_key_index_` (that counter was seeded high by a since-removed bug).
///
/// A swap blob is keyed by the chain-qualified network and the provider id:
/// `swap_<persistenceCode>_<id>`. The published unqualified `swap_<id>` key
/// is only a migration source: it is read, copied and finally removed only
/// when the row table proves that exactly one mainnet/testnet row claims that
/// id and it is the caller's network. Development-only regtest sources are
/// not compatibility targets.
class _Keys {
  static const swap = 'swap_';
  static const swapMasterKey = 'swap_master_key_';
  static const swapKeyIndex = 'swap_master_key_index_';
}

/// Row persistence for swap models: the app implements this over its own
/// database as a dumb row mapper; the engine never touches the database.
///
/// The network is part of the identity of every operation. The store never
/// looks a swap up, or writes, deletes or watches one, by its id alone.
abstract class SwapRowStore {
  Future<void> store(SwapModel swapModel);

  Future<bool> reopenSettlement(
    Network network,
    String swapId, {
    required bool isClaim,
    required String? verifiedTxid,
  });

  Future<SwapModel?> fetch(Network network, String swapId);

  /// Persistence codes of every row that claims [swapId], across both chains
  /// and every environment (regtest included).
  ///
  /// The published unqualified blob key `swap_<id>` names no chain, so proving
  /// which row may own it needs the whole identity space, not the caller's
  /// environment. A query that mapped models would hide a damaged row that
  /// still claims the id, so this reads the codes alone.
  Future<Set<String>> fetchNetworkCodes(String swapId);

  Stream<SwapModel> watch(Network network, String swapId);

  Future<List<SwapModel>> fetchAll({
    String? walletId,
    required Set<Network> networks,
  });

  Future<SwapModel?> fetchByTxId({
    required Set<Network> networks,
    required String txId,
  });

  Future<void> trash(Network network, String swapId);
}

/// Owns swap persistence, using the closed keychain capability for secrets.
class SwapStorage {
  final SwapRowStore _rows;
  final SwapKeychain _secrets;
  final Map<String, Lock> _writeLocks = {};
  final Map<String, Lock> _allocationLocks;
  final Map<String, Lock> _masterKeyLocks;

  SwapStorage({required this._rows, required this._secrets})
    : _allocationLocks = {},
      _masterKeyLocks = {};

  // Preserve the engine's exception-based storage contract. Only failure types
  // leave the custody boundary; a refused read never becomes an absent value.
  T _value<T>(Result<T, SecretFailure> result) => switch (result) {
    Ok(:final value) => value,
    Err(failure: BackgroundKeychainRefusedFailure()) =>
      throw const SwapKeychainRefusedException(),
    Err(:final failure) => throw Exception(
      'Swap keychain: ${failure.runtimeType}',
    ),
  };

  Future<String?> _readSecret(String key) async =>
      _value(await _secrets.read(key));
  Future<void> _writeSecret(String key, String value) async =>
      _value(await _secrets.write(key, value));
  Future<void> _deleteSecret(String key) async =>
      _value(await _secrets.delete(key));

  String _swapBlobKey(Network network, String id) =>
      '${_Keys.swap}${network.persistenceCode}_$id';

  String _writeLockKey(Network network, String swapId) =>
      '${network.persistenceCode}:$swapId';

  /// Serializes a fetch→merge→store critical section per `(network, swap)`, so
  /// the event pipeline and a repository writer can never interleave and drop
  /// each other's fields. Non-reentrant: [write] must not call [mutate] or
  /// [mutateAny] for the same swap.
  Future<T> mutate<T>(
    Network network,
    String swapId,
    Future<T> Function() write,
  ) => (_writeLocks[_writeLockKey(network, swapId)] ??= Lock()).synchronized(
    write,
  );

  /// Serializes a by-id write across every network [swapId] may be stored on.
  ///
  /// A by-id caller cannot name the chain from the id alone, and choosing the
  /// lock from a row read outside the critical section decides it from stale
  /// state: a row created in that window would be written under the other
  /// chain's lock, so two fetch→merge→store sections would interleave and the
  /// last store would drop the other's fields. Taking every candidate lock
  /// first closes that window by construction. Locks are always acquired in
  /// one sorted order, so concurrent by-id writes cannot deadlock.
  ///
  /// Non-reentrant, like [mutate]: [write] must not call [mutate] or
  /// [mutateAny] for the same swap.
  Future<T> mutateAny<T>(
    Set<Network> networks,
    String swapId,
    Future<T> Function() write,
  ) {
    final keys = {
      for (final network in networks) _writeLockKey(network, swapId),
    }.toList()..sort();
    Future<T> acquire(int index) => index == keys.length
        ? write()
        : (_writeLocks[keys[index]] ??= Lock()).synchronized(
            () => acquire(index + 1),
          );
    return acquire(0);
  }

  // LOCAL ROWS
  Future<void> store(SwapModel swap) => _rows.store(swap);

  /// Reopens only the settlement actually observed by the verifier.
  Future<bool> reopenSettlement(
    Network network,
    String swapId, {
    required bool isClaim,
    required String? verifiedTxid,
  }) => mutate(
    network,
    swapId,
    () => _rows.reopenSettlement(
      network,
      swapId,
      isClaim: isClaim,
      verifiedTxid: verifiedTxid,
    ),
  );

  Future<SwapModel?> fetch(Network network, String swapId) =>
      _rows.fetch(network, swapId);

  /// Resolves a legacy by-id call within one environment without arbitrarily
  /// choosing a chain when both contain that id.
  ///
  /// Claims are counted from the raw rows, not from converted models: a row
  /// that can no longer be mapped still holds the id, so ignoring it would let
  /// two claims look like one and answer with the other chain's swap.
  Future<SwapModel?> fetchUnique(Set<Network> networks, String swapId) async {
    final owners = await _rows.fetchNetworkCodes(swapId);
    final candidates = [
      for (final network in networks)
        if (owners.contains(network.persistenceCode)) network,
    ];
    if (candidates.length > 1) throw const SwapAmbiguousIdentityException();
    if (candidates.isEmpty) return null;
    return _rows.fetch(candidates.single, swapId);
  }

  /// Watches one id over the explicitly named networks of an environment.
  ///
  /// Each candidate event is only a change signal: what is emitted is the row
  /// [fetchUnique] resolves, so the id is never read from an arbitrary chain.
  /// An id the store holds on two candidate networks cannot be told apart, so
  /// the watch ends with [SwapAmbiguousIdentityException] and emits nothing
  /// more for it — the simplest recovery is a new subscription, which
  /// re-resolves on listen and works normally once the duplicate row is gone.
  Stream<SwapModel> watchAny(Set<Network> networks, String swapId) {
    late final StreamController<SwapModel> controller;
    final subscriptions = <StreamSubscription<SwapModel>>[];
    var terminated = false;

    Future<void> onCandidate() async {
      if (terminated) return;
      try {
        final model = await fetchUnique(networks, swapId);
        if (terminated || model == null) return;
        controller.add(model);
      } on SwapAmbiguousIdentityException {
        if (terminated) return;
        terminated = true;
        controller.addError(const SwapAmbiguousIdentityException());
        await controller.close();
      } catch (error, stackTrace) {
        if (terminated) return;
        controller.addError(error, stackTrace);
      }
    }

    controller = StreamController<SwapModel>(
      onListen: () {
        for (final network in networks) {
          subscriptions.add(
            _rows
                .watch(network, swapId)
                .listen(
                  (_) => unawaited(onCandidate()),
                  onError: (Object error, StackTrace stackTrace) {
                    if (terminated) return;
                    controller.addError(error, stackTrace);
                  },
                ),
          );
        }
      },
      onCancel: () async {
        terminated = true;
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
        subscriptions.clear();
      },
    );
    return controller.stream;
  }

  Future<LnReceiveSwapModel?> fetchLnReceiveSwapModel(
    Network network,
    String swapId,
  ) async {
    final swap = await fetch(network, swapId);
    return switch (swap) {
      LnReceiveSwapModel() => swap,
      _ => null,
    };
  }

  Future<LnSendSwapModel?> fetchLnSendSwapModel(
    Network network,
    String swapId,
  ) async {
    final swap = await fetch(network, swapId);
    return switch (swap) {
      LnSendSwapModel() => swap,
      _ => null,
    };
  }

  Future<ChainSwapModel?> fetchChainSwapModel(
    Network network,
    String swapId,
  ) async {
    final swap = await fetch(network, swapId);
    return switch (swap) {
      ChainSwapModel() => swap,
      _ => null,
    };
  }

  Future<List<SwapModel>> fetchAll({
    String? walletId,
    required Set<Network> networks,
  }) => _rows.fetchAll(walletId: walletId, networks: networks);

  Future<SwapModel?> fetchByTxId({
    required Set<Network> networks,
    required String txId,
  }) => _rows.fetchByTxId(networks: networks, txId: txId);

  Future<void> trash(Network network, String swapId) =>
      _rows.trash(network, swapId);

  Future<void> deleteFromSecureStorage(Network network, String swapId) async {
    try {
      await _deleteSecret(_swapBlobKey(network, swapId));
      if (network.env == NetworkEnv.regtest) return;
      final owners = await _rows.fetchNetworkCodes(swapId);
      if (!_mayAdoptPublishedBlob(network, owners)) {
        swapsLog.fine(
          'SWAPS: kept the published blob of $swapId — '
          'its owning row is not proven',
        );
        return;
      }
      await _deleteSecret('${_Keys.swap}$swapId');
    } catch (e) {
      swapsLog.fine('Error deleting swap from secure storage: $e');
    }
  }

  /// Whether the published unqualified blob `swap_<id>` may belong to
  /// [network]. That key names no chain, so its owner is proven only when
  /// exactly one row claims the id and it is [network]'s. Anything else — a
  /// shared id, another chain, another environment, or regtest — leaves the
  /// key untouched: its only copy may be a swap of that other row, and losing
  /// it loses the swap.
  bool _mayAdoptPublishedBlob(Network network, Set<String> owners) =>
      network.env != NetworkEnv.regtest &&
      owners.length == 1 &&
      owners.single == network.persistenceCode;

  // SECURE STORAGE — SWAP MASTER KEY
  //
  // Keyed per network AND the default wallet's seed fingerprint, never by a
  // network alone: the fingerprint guarantees a different default wallet (or
  // a stale key the iOS keychain kept after the app was deleted) can never
  // be read for the current wallet.
  String _swapMasterKeyStorageKey(BoltzNetwork network, String fingerprint) =>
      '${_Keys.swapMasterKey}${network.value}_$fingerprint';

  Future<void> storeSwapMasterKey(
    SwapMasterKeyModel swapMasterKey, {
    required String walletFingerprint,
  }) async {
    final key = _swapMasterKeyStorageKey(
      swapMasterKey.boltzNetwork,
      walletFingerprint,
    );
    await (_masterKeyLocks[key] ??= Lock()).synchronized(() async {
      if (await _readSecret(key) != null) return;
      await _writeSecret(key, jsonEncode(swapMasterKey.toJson()));
    });
  }

  Future<bool> swapMasterKeyExists(
    BoltzNetwork network, {
    required String walletFingerprint,
  }) async {
    final value = await _readSecret(
      _swapMasterKeyStorageKey(network, walletFingerprint),
    );
    return value != null;
  }

  Future<SwapMasterKeyModel> fetchSwapMasterKey(
    BoltzNetwork network, {
    required String walletFingerprint,
  }) async {
    final jsonString = await _readSecret(
      _swapMasterKeyStorageKey(network, walletFingerprint),
    );
    if (jsonString == null) {
      throw SwapsException(
        'no swap master key in secure storage for wallet $walletFingerprint '
        'on ${network.value}',
      );
    }
    return _decodeMasterKey(jsonString);
  }

  /// Deletes the wallet's network-qualified key blob while retaining the
  /// fingerprint high-water index shared by all environments and old creates.
  Future<void> deleteSwapMasterKey(
    BoltzNetwork network, {
    required String walletFingerprint,
  }) {
    final key = _swapMasterKeyStorageKey(network, walletFingerprint);
    return (_masterKeyLocks[key] ??= Lock()).synchronized(
      () => _deleteSecret(key),
    );
  }

  /// Refuses deletion if the stored key changed since it was confirmed.
  Future<bool> deleteSwapMasterKeyIfMatches(
    BoltzNetwork network, {
    required String walletFingerprint,
    required String keyFingerprint,
  }) {
    final key = _swapMasterKeyStorageKey(network, walletFingerprint);
    return (_masterKeyLocks[key] ??= Lock()).synchronized(() async {
      final stored = await _readSecret(key);
      if (stored == null) return false;
      final model = _decodeMasterKey(stored);
      if (model.fingerprint != keyFingerprint ||
          model.network != network.value) {
        return false;
      }
      await _deleteSecret(key);
      return true;
    });
  }

  static SwapMasterKeyModel _decodeMasterKey(String record) {
    try {
      final decoded = jsonDecode(record);
      if (decoded is Map<String, dynamic>) {
        return SwapMasterKeyModel.fromJson(decoded);
      }
    } on FormatException {
      // A decoder exception may carry the original key record.
    }
    throw const FormatException('Unreadable swap key record');
  }

  // Keyed by the swap master key's fingerprint, not the network: the swap
  // key material is network-independent, so a per-network counter would
  // reuse child keys.
  Future<int?> getSwapKeyIndex(String swapMasterKeyFingerprint) async {
    final value = await _readSecret(
      '${_Keys.swapKeyIndex}$swapMasterKeyFingerprint',
    );
    if (value == null) return null;
    return int.tryParse(value);
  }

  Future<void> setSwapKeyIndex(
    String swapMasterKeyFingerprint,
    int index,
  ) async {
    await _writeSecret(
      '${_Keys.swapKeyIndex}$swapMasterKeyFingerprint',
      index.toString(),
    );
  }

  /// Reserves on the shared canonical fingerprint authority before returning.
  Future<int> reserveSwapKeyIndex(String fingerprint, int count, int floor) =>
      (_allocationLocks[fingerprint] ??= Lock()).synchronized(() async {
        final stored = await getSwapKeyIndex(fingerprint);
        final current = stored != null && stored > floor ? stored : floor;
        await setSwapKeyIndex(fingerprint, current + count);
        return current;
      });

  // SECURE STORAGE — BULL_SDK SWAP OBJECTS
  Future<void> storeBtcLnSwap(Network network, BtcLnSwap swap) async {
    await _writeSecret(_swapBlobKey(network, swap.id), await swap.toJson());
  }

  Future<void> storeLbtcLnSwap(Network network, LbtcLnSwap swap) async {
    await _writeSecret(_swapBlobKey(network, swap.id), await swap.toJson());
  }

  Future<void> storeChainSwap(Network network, ChainSwap swap) async {
    await _writeSecret(_swapBlobKey(network, swap.id), await swap.toJson());
  }

  /// The stored blob for [network], handed to [onLoad] before it is parsed.
  ///
  /// [onLoad] is required: it points a stored swap at the server the caller
  /// talks to now. A default identity would silently keep credentials a server
  /// change was meant to replace.
  Future<String> readSwapBlob(
    Network network,
    String swapId, {
    required String Function(String blob) onLoad,
  }) async {
    final key = _swapBlobKey(network, swapId);
    final jsonSwap = await _readSecret(key);
    if (jsonSwap != null) return onLoad(jsonSwap);

    // Migration only: the historical published blob keys carried no chain.
    // Development-only regtest sources are not compatibility targets, and the
    // published key is adopted only when the row table proves this network
    // owns the id — a blob claimed by two rows (or by another chain) is never
    // read, copied or removed. The copy is verified before the published key
    // is removed; an interrupted migration simply retries on next read, and
    // an ambiguous one leaves its source intact.
    if (network.env == NetworkEnv.regtest) {
      throw SwapsException(
        'no secure-storage blob for swap $swapId on '
        '${network.persistenceCode}',
      );
    }
    final owners = await _rows.fetchNetworkCodes(swapId);
    if (!_mayAdoptPublishedBlob(network, owners)) {
      throw SwapsException(
        'no secure-storage blob for swap $swapId on ${network.persistenceCode}'
        '${owners.isEmpty ? '' : ' — the id is claimed by ${owners.join(', ')}'}',
      );
    }
    final legacyKey = '${_Keys.swap}$swapId';
    final legacy = await _readSecret(legacyKey);
    if (legacy != null) {
      await _writeSecret(key, legacy);
      if (await _readSecret(key) != legacy) {
        throw SwapsException('swap blob migration could not be verified');
      }
      await _deleteSecret(legacyKey);
      return onLoad(legacy);
    }

    throw SwapsException(
      'no secure-storage blob for swap $swapId on '
      '${network.persistenceCode} — the row exists but its '
      'key material is gone (keychain cleared or partial delete)',
    );
  }

  Future<String?> storedSwapBlob(Network network, String swapId) async {
    try {
      return await readSwapBlob(network, swapId, onLoad: (blob) => blob);
    } on SwapsException {
      return null;
    }
  }

  Future<void> storeSwapBlob(Network network, String swapId, String blob) =>
      _writeSecret(_swapBlobKey(network, swapId), blob);

  Future<BtcLnSwap> fetchBtcLnSwap(
    Network network,
    String swapId, {
    required String Function(String blob) onLoad,
  }) async => BtcLnSwap.fromJson(
    jsonStr: await readSwapBlob(network, swapId, onLoad: onLoad),
  );

  Future<LbtcLnSwap> fetchLbtcLnSwap(
    Network network,
    String swapId, {
    required String Function(String blob) onLoad,
  }) async => LbtcLnSwap.fromJson(
    jsonStr: await readSwapBlob(network, swapId, onLoad: onLoad),
  );

  Future<ChainSwap> fetchChainSwap(
    Network network,
    String swapId, {
    required String Function(String blob) onLoad,
  }) async => ChainSwap.fromJson(
    jsonStr: await readSwapBlob(network, swapId, onLoad: onLoad),
  );
}
