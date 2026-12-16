import 'dart:io';
import 'dart:typed_data';

import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:primitives/primitives.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../domain/public_wallet_descriptor.dart';
import '../../codec/bitcoin_transaction_decoder.dart';
import '../freeze_authority.dart' show NativeFreezeLockStore;
import 'electrum_cache_datasource.dart';
import 'native_store_errors.dart';

/// The BDK wallet store at its published path. Opening a persister can
/// itself write, so callers hold the writer lock and never retry afterward.
///
/// **Invariant: BDK's `lockOutpoint` is reserved for user freezes.** This is
/// the only place that calls it or `unlockOutpoint`; the native-write gate
/// rejects every other caller. A lock persists in the store (BDK's own
/// `bdk_wallet_locked_outpoints` table) and excludes the outpoint from the
/// builders' optional inputs, so nothing transient (a reservation, a Payjoin
/// candidate, a request's exclusions) is ever locked, not even for one build:
/// a command persists what it staged, a refused build included.
final class BdkWalletStoreDatasource implements NativeFreezeLockStore {
  bdk.Wallet? _wallet;
  final bdk.Persister _persister;

  BdkWalletStoreDatasource._(bdk.Wallet wallet, this._persister)
    : _wallet = wallet;

  bdk.Wallet get wallet =>
      _wallet ?? (throw StateError('Bitcoin wallet store is closed'));

  static bdk.Network? network(Network network) => switch (network) {
    BitcoinNetwork.mainnet => bdk.Network.bitcoin,
    // SHRINCSnet prototype, testnet mode runs on the signet genesis.
    BitcoinNetwork.testnet => bdk.Network.signet,
    BitcoinNetwork.regtest => bdk.Network.regtest,
    _ => null,
  };

  static bdk.NetworkKind _kind(bdk.Network network) =>
      network == bdk.Network.bitcoin
      ? bdk.NetworkKind.main
      : bdk.NetworkKind.test;

  /// Loads an existing store. Throws [NativeStoreMissing] when it is absent,
  /// so loading never creates one, and [NativeNetworkUnsupported] when the
  /// store or the key belongs to another network.
  static BdkWalletStoreDatasource load(
    String path,
    BitcoinWalletDescriptor descriptor,
  ) {
    if (!File(path).existsSync()) throw const NativeStoreMissing();
    final expected = network(descriptor.key.network);
    if (expected == null) throw const NativeNetworkUnsupported();
    final kind = _kind(expected);
    final external = bdk.Descriptor(
      descriptor: descriptor.externalDescriptor,
      networkKind: kind,
    );
    bdk.Descriptor? internal;
    bdk.Persister? persister;
    try {
      internal = bdk.Descriptor(
        descriptor: descriptor.internalDescriptor,
        networkKind: kind,
      );
      persister = bdk.Persister.newSqlite(path: path);
      final wallet = bdk.Wallet.load(
        descriptor: external,
        changeDescriptor: internal,
        persister: persister,
        lookahead: 25,
      );
      if (wallet.network() != expected) {
        wallet.dispose();
        throw const NativeNetworkUnsupported();
      }
      return BdkWalletStoreDatasource._(wallet, persister);
    } on Object {
      persister?.dispose();
      rethrow;
    } finally {
      external.dispose();
      internal?.dispose();
    }
  }

  /// Publishes a closed database: a killed create may leave a valid SQLite
  /// persister with no wallet, so only the staging file may be discarded.
  static void create(String path, BitcoinWalletDescriptor descriptor) {
    final expected = network(descriptor.key.network);
    if (expected == null) throw const NativeNetworkUnsupported();
    final staging = '$path.creating';
    _deleteSqlite(staging);
    final kind = _kind(expected);
    final external = bdk.Descriptor(
      descriptor: descriptor.externalDescriptor,
      networkKind: kind,
    );
    bdk.Descriptor? internal;
    bdk.Persister? persister;
    bdk.Wallet? wallet;
    try {
      internal = bdk.Descriptor(
        descriptor: descriptor.internalDescriptor,
        networkKind: kind,
      );
      persister = bdk.Persister.newSqlite(path: staging);
      wallet = bdk.Wallet(
        descriptor: external,
        changeDescriptor: internal,
        network: expected,
        persister: persister,
        lookahead: 25,
      );
      wallet.persist(persister: persister);
    } finally {
      wallet?.dispose();
      persister?.dispose();
      external.dispose();
      internal?.dispose();
    }
    File(staging).renameSync(path);
  }

  /// Removes the store, an interrupted creation and the disposable parents
  /// sidecar.
  static void delete(String path) {
    for (final base in [
      path,
      '$path.creating',
      ElectrumCacheDatasource.pathFor(path),
    ]) {
      _deleteSqlite(base);
    }
  }

  /// Returns spent outpoint keys (`txid:vout`) for [txids] stored in the
  /// wallet's transaction graph, including non-canonical unconfirmed transactions.
  static Set<String> storedSpentOutpoints(String path, Set<String> txids) {
    if (txids.isEmpty || !File(path).existsSync()) return const {};
    final spent = <String>{};
    Database? db;
    try {
      db = sqlite3.open(path, mode: OpenMode.readOnly);
      for (final txid in txids) {
        final rows = db.select('SELECT raw_tx FROM bdk_txs WHERE txid = ?', [
          txid.toLowerCase(),
        ]);
        if (rows.isEmpty) continue;
        final raw = rows.first['raw_tx'];
        if (raw is Uint8List) {
          final decoded = decodeBitcoinTransaction(raw);
          for (final input in decoded.inputs) {
            spent.add('${input.txId}:${input.vout}');
          }
        }
      }
    } on Exception {
      // Best-effort read of stored non-canonical transactions.
    } finally {
      db?.close();
    }
    return spent;
  }

  static void _deleteSqlite(String path) {
    for (final suffix in ['', '-journal', '-wal', '-shm']) {
      final file = File('$path$suffix');
      if (file.existsSync()) file.deleteSync();
    }
  }

  static Outpoint _outpoint(bdk.OutPoint outpoint) =>
      (txId: outpoint.txid.toString(), vout: outpoint.vout);

  static bdk.OutPoint _native(Outpoint outpoint) => bdk.OutPoint(
    txid: bdk.Txid.fromString(hex: outpoint.txId),
    vout: outpoint.vout,
  );

  /// The user freezes this store holds as native locks.
  @override
  Set<Outpoint> lockedOutpoints() => {
    for (final outpoint in wallet.listLockedOutpoints()) _outpoint(outpoint),
  };

  /// Every output the wallet owns, spent ones included: an input of an
  /// unconfirmed transaction is replaced with its original's inputs.
  @override
  Set<Outpoint> ownedOutputs() => {
    for (final output in wallet.listOutput()) _outpoint(output.outpoint),
  };

  /// Stages a user freeze; [persist] writes it.
  @override
  void lock(Outpoint outpoint) =>
      wallet.lockOutpoint(outpoint: _native(outpoint));

  /// Stages the lift of a user freeze; [persist] writes it.
  @override
  void unlock(Outpoint outpoint) =>
      wallet.unlockOutpoint(outpoint: _native(outpoint));

  /// True when the persister wrote changes.
  @override
  bool persist() => wallet.persist(persister: _persister);

  /// Closes SQLite and transfers ownership of the in-memory wallet to the
  /// caller. The pinned BDK wallet owns its graph, not the persister borrowed
  /// to load it. The caller must dispose this handle and cannot persist it
  /// through this store.
  bdk.Wallet detach() {
    final detached = wallet;
    _wallet = null;
    try {
      _persister.dispose();
      return detached;
    } on Object {
      detached.dispose();
      rethrow;
    }
  }

  void close() {
    final wallet = _wallet;
    if (wallet == null) return;
    _wallet = null;
    try {
      wallet.dispose();
    } finally {
      _persister.dispose();
    }
  }
}
