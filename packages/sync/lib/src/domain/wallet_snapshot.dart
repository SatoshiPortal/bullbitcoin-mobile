import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'address_usage.dart';
import 'sync_failure.dart';
import 'wallet_values.dart';

/// One immutable local publication. No sync or spend admission is implied.
final class WalletSnapshot {
  final Balances balances;
  final ChainTransactionList history;
  final AddressBook addresses;

  /// Native order, independent of freeze policy. Liquid includes L-BTC only.
  final List<NativeUtxo> _utxos;

  /// Null when the freeze policy is unknown; not an empty partition.
  final CoinPartition? coins;
  final OwnershipIndex? _ownership;

  @internal
  const WalletSnapshot({
    required this.balances,
    required this.history,
    required this.addresses,
    required this._utxos,
    required this.coins,
    required this._ownership,
  });

  /// Counts each transaction once per paying address and sums all coins.
  /// Liquid uses confidential addresses. Raw outputs include frozen coins.
  @useResult
  Result<Map<String, AddressUsage>, SyncFailure> addressUsage() =>
      computeAddressUsage(transactions: history, utxos: _utxos);

  /// Outpoints of unspent native coins in native order. Liquid includes L-BTC only.
  List<Outpoint> get outpoints =>
      List.unmodifiable(_utxos.map((u) => u.outpoint));

  /// Count of unspent native coins in this snapshot.
  int get utxoCount => _utxos.length;

  /// Null for Liquid. Bitcoin includes revealed scripts and lookahead.
  bool? ownsScript(Uint8List script) => _ownership?.ownsScript(script);

  /// Null for Liquid. Bitcoin ownership includes spent outputs.
  bool? ownsOutpoint(Outpoint outpoint) => _ownership?.ownsOutpoint(outpoint);
}

/// Native UTXO facts, without an assertion about freeze policy.
sealed class NativeUtxo {
  final Outpoint outpoint;
  final BigInt amountSat;

  const NativeUtxo._(this.outpoint, this.amountSat);

  @internal
  factory NativeUtxo.fromCoin(Coin coin) => switch (coin) {
    BitcoinCoin() => BitcoinUtxo._(coin),
    LiquidCoin() => LiquidUtxo._(coin),
  };

  @internal
  Coin classify({required bool frozen});
}

final class BitcoinUtxo extends NativeUtxo {
  final Uint8List scriptPubkey;
  final String? address;
  final Keychain keychain;
  final int confirmations;

  BitcoinUtxo._(BitcoinCoin coin)
    : scriptPubkey = coin.scriptPubkey,
      address = coin.address,
      keychain = coin.keychain,
      confirmations = coin.confirmations,
      super._(coin.outpoint, coin.amountSat);

  @override
  Coin classify({required bool frozen}) => BitcoinCoin.fromImmutableScript(
    outpoint: outpoint,
    amountSat: amountSat,
    scriptPubkey: scriptPubkey,
    address: address,
    keychain: keychain,
    confirmations: confirmations,
    frozen: frozen,
  );
}

final class LiquidUtxo extends NativeUtxo {
  /// Hex, as LWK reports it.
  final String scriptPubkey;
  final String standardAddress;
  final String confidentialAddress;
  final int? blockHeight;

  LiquidUtxo._(LiquidCoin coin)
    : scriptPubkey = coin.scriptPubkey,
      standardAddress = coin.standardAddress,
      confidentialAddress = coin.confidentialAddress,
      blockHeight = coin.blockHeight,
      super._(coin.outpoint, coin.amountSat);

  @override
  Coin classify({required bool frozen}) => LiquidCoin(
    outpoint: outpoint,
    amountSat: amountSat,
    scriptPubkey: scriptPubkey,
    standardAddress: standardAddress,
    confidentialAddress: confidentialAddress,
    blockHeight: blockHeight,
    frozen: frozen,
  );
}

/// One exhaustive classification, in native order within each group.
final class CoinPartition {
  final CoinList all;

  /// Unfrozen candidates, not admission or a reservation.
  final CoinList spendable;
  final CoinList frozen;

  CoinPartition._(this.spendable, this.frozen)
    : all = CoinList([...spendable, ...frozen]);

  @internal
  factory CoinPartition.classify(Iterable<Coin> coins) {
    final spendable = <Coin>[];
    final frozen = <Coin>[];
    for (final coin in coins) {
      (coin.frozen ? frozen : spendable).add(coin);
    }
    return CoinPartition._(CoinList(spendable), CoinList(frozen));
  }
}
