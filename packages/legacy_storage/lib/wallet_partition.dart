import 'package:meta/meta.dart';
import 'package:sqlite3/sqlite3.dart';

/// Revision of the split-v1 wallet partition.
///
/// The classification rules are frozen: a stored wallet is either admitted as
/// a mainnet wallet, excluded because its id and network prove it belongs to a
/// non-mainnet network, or quarantined because the evidence is incomplete or
/// contradictory.
const legacyWalletPartitionVersion = 1;

/// The split-v1 disposition of one historical wallet row.
enum LegacyWalletClass {
  /// The id proves mainnet and the stored network matches exactly.
  admittedMainnet,

  /// The id and stored network both prove a non-mainnet network.
  excludedNonMainnet,

  /// The row cannot be proven either way and must not be promoted.
  quarantinedUnknown,
}

/// An immutable classification of every `wallet_metadatas` row.
///
/// [classes] preserves the id ordering of the source read. The three id sets
/// are disjoint and together cover every classified id.
final class LegacyWalletPartition {
  /// The class of each source wallet id.
  final Map<String, LegacyWalletClass> classes;

  /// Ids admitted as mainnet wallets.
  final Set<String> admittedIds;

  /// Ids excluded as proven non-mainnet wallets.
  final Set<String> excludedIds;

  /// Ids whose evidence is incomplete or contradictory.
  final Set<String> quarantinedIds;

  LegacyWalletPartition._raw(
    this.classes,
    this.admittedIds,
    this.excludedIds,
    this.quarantinedIds,
  );

  factory LegacyWalletPartition._(Map<String, LegacyWalletClass> classes) {
    final snapshot = Map<String, LegacyWalletClass>.unmodifiable(classes);
    return LegacyWalletPartition._raw(
      snapshot,
      Set<String>.unmodifiable(
        snapshot.entries
            .where((entry) => entry.value == LegacyWalletClass.admittedMainnet)
            .map((entry) => entry.key),
      ),
      Set<String>.unmodifiable(
        snapshot.entries
            .where(
              (entry) => entry.value == LegacyWalletClass.excludedNonMainnet,
            )
            .map((entry) => entry.key),
      ),
      Set<String>.unmodifiable(
        snapshot.entries
            .where(
              (entry) => entry.value == LegacyWalletClass.quarantinedUnknown,
            )
            .map((entry) => entry.key),
      ),
    );
  }
}

/// Classifies the historical wallet table without writing to [source].
///
/// Only `id`, `network` and `xpub` are read, ordered by id. A row whose stored
/// id is not a string cannot be keyed and fails closed with a
/// [FormatException]; so does a duplicate id, which the real primary key
/// forbids and which the helper refuses to collapse silently.
@useResult
LegacyWalletPartition readLegacyWalletPartition(Database source) {
  final rows = source.select(
    'SELECT id, network, xpub FROM wallet_metadatas ORDER BY id',
  );
  final classes = <String, LegacyWalletClass>{};
  final ids = <String>{};
  for (final row in rows) {
    final id = row['id'];
    if (id is! String) {
      throw const FormatException('wallet_metadatas row has no readable id');
    }
    if (!ids.add(id)) {
      throw FormatException('duplicate wallet_metadatas id');
    }
    classes[id] = _classify(id, row['network'], row['xpub']);
  }
  return LegacyWalletPartition._(classes);
}

final _origin = RegExp(r'\[([a-fA-F0-9]+)/(\d+h)/(\d+h)/(\d+h)\]');

LegacyWalletClass _classify(
  String id,
  Object? storedNetwork,
  Object? storedXpub,
) {
  if (storedNetwork is! String || storedXpub is! String) {
    return LegacyWalletClass.quarantinedUnknown;
  }
  final match = _origin.firstMatch(id);
  if (match == null) return LegacyWalletClass.quarantinedUnknown;
  final purpose = match.group(2);
  if (purpose != '44h' && purpose != '49h' && purpose != '84h') {
    return LegacyWalletClass.quarantinedUnknown;
  }
  final coin = match.group(3);
  final liquid = _isLiquid(id);
  final regtest = id.endsWith(':regtest');
  // The published migration admits a 0h mainnet row even when its stored key
  // carries a testnet prefix; this decision is preserved, not repaired.
  switch (coin) {
    case '0h':
      return !liquid && !regtest && storedNetwork == 'bitcoinMainnet'
          ? LegacyWalletClass.admittedMainnet
          : LegacyWalletClass.quarantinedUnknown;
    case '1776h':
      return liquid && !regtest && storedNetwork == 'liquidMainnet'
          ? LegacyWalletClass.admittedMainnet
          : LegacyWalletClass.quarantinedUnknown;
    case '1h':
      // A mainnet key prefix contradicts a test-network id on either chain.
      if (_hasMainnetKeyPrefix(storedXpub)) {
        return LegacyWalletClass.quarantinedUnknown;
      }
      if (liquid) {
        final expected = regtest ? 'liquidRegtest' : 'liquidTestnet';
        return storedNetwork == expected
            ? LegacyWalletClass.excludedNonMainnet
            : LegacyWalletClass.quarantinedUnknown;
      }
      final expected = regtest ? 'bitcoinRegtest' : 'bitcoinTestnet';
      return storedNetwork == expected
          ? LegacyWalletClass.excludedNonMainnet
          : LegacyWalletClass.quarantinedUnknown;
    default:
      return LegacyWalletClass.quarantinedUnknown;
  }
}

/// Matches the published schema_15_to_16 wrapper detection exactly.
bool _isLiquid(String id) =>
    id.contains('elwpkh(') ||
    id.contains('elsh(wpkh(') ||
    id.contains('elpkh(');

bool _hasMainnetKeyPrefix(String xpub) =>
    xpub.startsWith('xpub') ||
    xpub.startsWith('ypub') ||
    xpub.startsWith('zpub');
