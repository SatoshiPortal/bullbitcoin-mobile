import 'dart:typed_data';

import 'package:legacy_storage/legacy_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

final class _Vector {
  final String description;
  final String id;
  final Object? network;
  final Object? xpub;
  final LegacyWalletClass expected;

  const _Vector({
    required this.description,
    required this.id,
    required this.network,
    required this.xpub,
    required this.expected,
  });
}

final class _Fixture {
  final Database database;

  _Fixture._(this.database);

  factory _Fixture(List<_Vector> vectors, {bool primaryKey = true}) {
    final database = sqlite3.openInMemory();
    database.execute('''
      CREATE TABLE wallet_metadatas (
        id TEXT NOT NULL${primaryKey ? ' PRIMARY KEY' : ''},
        network TEXT,
        xpub TEXT
      )
    ''');
    for (final vector in vectors) {
      database.execute(
        'INSERT INTO wallet_metadatas (id, network, xpub) VALUES (?, ?, ?)',
        [vector.id, vector.network, vector.xpub],
      );
    }
    return _Fixture._(database);
  }

  void close() => database.close();
}

const _admitted = LegacyWalletClass.admittedMainnet;
const _excluded = LegacyWalletClass.excludedNonMainnet;
const _quarantined = LegacyWalletClass.quarantinedUnknown;

final _vectors = <_Vector>[
  // Mainnet wallets admitted by coherent id and exact stored network.
  const _Vector(
    description: 'Bitcoin mainnet with an xpub',
    id: 'wpkh([73c5da0a/84h/0h/0h])xpub6Mainnet/0/*',
    network: 'bitcoinMainnet',
    xpub: 'xpub6Mainnet',
    expected: _admitted,
  ),
  const _Vector(
    description: 'Bitcoin mainnet under a 49h purpose',
    id: 'sh(wpkh([73c5da0a/49h/0h/0h]))ypub6Mainnet/0/*',
    network: 'bitcoinMainnet',
    xpub: 'ypub6Mainnet',
    expected: _admitted,
  ),
  const _Vector(
    description: 'Bitcoin mainnet under a 44h purpose',
    id: 'pkh([73c5da0a/44h/0h/0h])zpub6Mainnet/0/*',
    network: 'bitcoinMainnet',
    xpub: 'zpub6Mainnet',
    expected: _admitted,
  ),
  const _Vector(
    description: 'published anomaly: 0h mainnet row carrying a tpub',
    id: 'wpkh([73c5da0a/84h/0h/0h])tpubAnomaly/0/*',
    network: 'bitcoinMainnet',
    xpub: 'tpubAnomaly',
    expected: _admitted,
  ),
  const _Vector(
    description: 'published anomaly: 0h mainnet row carrying a vpub',
    id: 'wpkh([73c5da0a/84h/0h/0h])vpubAnomaly/0/*',
    network: 'bitcoinMainnet',
    xpub: 'vpubAnomaly',
    expected: _admitted,
  ),
  const _Vector(
    description: 'published anomaly: 0h mainnet row carrying a upub',
    id: 'wpkh([73c5da0a/84h/0h/0h])upubAnomaly/0/*',
    network: 'bitcoinMainnet',
    xpub: 'upubAnomaly',
    expected: _admitted,
  ),
  const _Vector(
    description: 'Liquid mainnet with an elwpkh wrapper',
    id: 'elwpkh([73c5da0a/84h/1776h/0h])xpub6Liquid/0/*',
    network: 'liquidMainnet',
    xpub: 'xpub6Liquid',
    expected: _admitted,
  ),
  const _Vector(
    description: 'Liquid mainnet with an elsh(wpkh wrapper',
    id: 'elsh(wpkh([73c5da0a/84h/1776h/0h]))xpub6LiquidSh/0/*',
    network: 'liquidMainnet',
    xpub: 'xpub6LiquidSh',
    expected: _admitted,
  ),
  const _Vector(
    description: 'Liquid mainnet with an elpkh wrapper',
    id: 'elpkh([73c5da0a/44h/1776h/0h])vpubLiquid/0/*',
    network: 'liquidMainnet',
    xpub: 'vpubLiquid',
    expected: _admitted,
  ),
  const _Vector(
    description: 'Bitcoin mainnet with an uppercase fingerprint',
    id: 'wpkh([AABBCCDD/84h/0h/0h])xpubUpper/0/*',
    network: 'bitcoinMainnet',
    xpub: 'xpubUpper',
    expected: _admitted,
  ),

  // Non-mainnet wallets excluded only by coherent id and exact network.
  const _Vector(
    description: 'Bitcoin testnet',
    id: 'wpkh([73c5da0a/84h/1h/0h])tpubTestnet/0/*',
    network: 'bitcoinTestnet',
    xpub: 'tpubTestnet',
    expected: _excluded,
  ),
  const _Vector(
    description: 'Bitcoin testnet under a 44h purpose',
    id: 'pkh([73c5da0a/44h/1h/0h])upubTestnet/0/*',
    network: 'bitcoinTestnet',
    xpub: 'upubTestnet',
    expected: _excluded,
  ),
  const _Vector(
    description: 'Bitcoin regtest',
    id: 'wpkh([73c5da0a/84h/1h/0h]):regtest',
    network: 'bitcoinRegtest',
    xpub: 'tpubRegtest',
    expected: _excluded,
  ),
  const _Vector(
    description: 'Liquid testnet',
    id: 'elwpkh([73c5da0a/84h/1h/0h])upubLiquidTest/0/*',
    network: 'liquidTestnet',
    xpub: 'upubLiquidTest',
    expected: _excluded,
  ),
  const _Vector(
    description: 'Liquid regtest',
    id: 'elwpkh([73c5da0a/84h/1h/0h]):regtest',
    network: 'liquidRegtest',
    xpub: 'tpubLiquidRegtest',
    expected: _excluded,
  ),
  const _Vector(
    description: 'Liquid testnet with an elsh(wpkh wrapper',
    id: 'elsh(wpkh([73c5da0a/49h/1h/0h]))tpubLiquidSh/0/*',
    network: 'liquidTestnet',
    xpub: 'tpubLiquidSh',
    expected: _excluded,
  ),

  // Contradictions and missing evidence remain quarantined.
  const _Vector(
    description: '1h Bitcoin row carrying an xpub',
    id: 'wpkh([73c5da0a/84h/1h/0h])xpubTestnet/0/*',
    network: 'bitcoinTestnet',
    xpub: 'xpubTestnet',
    expected: _quarantined,
  ),
  const _Vector(
    description: '1h Liquid row carrying a zpub',
    id: 'elwpkh([73c5da0a/84h/1h/0h])zpubLiquidTest/0/*',
    network: 'liquidTestnet',
    xpub: 'zpubLiquidTest',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'unresolved stored network even with an xpub',
    id: 'wpkh([73c5da0a/84h/0h/0h])xpubUnresolved/0/*',
    network: 'unresolved',
    xpub: 'xpubUnresolved',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'unknown stored network code',
    id: 'wpkh([73c5da0a/84h/0h/0h])xpubUnknown/0/*',
    network: 'legacyNetwork',
    xpub: 'xpubUnknown',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'null stored network',
    id: 'wpkh([73c5da0a/84h/0h/0h])xpubNullNetwork/0/*',
    network: null,
    xpub: 'xpubNullNetwork',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'null stored xpub',
    id: 'wpkh([73c5da0a/84h/0h/0h])xpubNull/0/*',
    network: 'bitcoinMainnet',
    xpub: null,
    expected: _quarantined,
  ),
  _Vector(
    description: 'blob stored network',
    id: 'wpkh([73c5da0a/84h/0h/0h])xpubBlobNetwork/0/*',
    network: Uint8List.fromList([1, 2]),
    xpub: 'xpubBlobNetwork',
    expected: _quarantined,
  ),
  _Vector(
    description: 'blob stored xpub',
    id: 'wpkh([73c5da0a/84h/0h/0h])xpubBlob/0/*',
    network: 'bitcoinMainnet',
    xpub: Uint8List.fromList([3, 4]),
    expected: _quarantined,
  ),
  const _Vector(
    description: '0h Bitcoin id with a testnet stored network',
    id: 'wpkh([73c5da0a/84h/0h/0h])xpubMismatch/0/*',
    network: 'bitcoinTestnet',
    xpub: 'xpubMismatch',
    expected: _quarantined,
  ),
  const _Vector(
    description: '1776h Liquid id with a liquid testnet stored network',
    id: 'elwpkh([73c5da0a/84h/1776h/0h])xpubLiquidMismatch/0/*',
    network: 'liquidTestnet',
    xpub: 'xpubLiquidMismatch',
    expected: _quarantined,
  ),
  const _Vector(
    description: '0h id with a Liquid wrapper on Bitcoin mainnet',
    id: 'elwpkh([73c5da0a/84h/0h/0h])xpubCoinContradiction/0/*',
    network: 'bitcoinMainnet',
    xpub: 'xpubCoinContradiction',
    expected: _quarantined,
  ),
  const _Vector(
    description: '1776h id without a Liquid wrapper',
    id: 'wpkh([73c5da0a/84h/1776h/0h])xpubCoinContradictionTwo/0/*',
    network: 'liquidMainnet',
    xpub: 'xpubCoinContradictionTwo',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'Bitcoin testnet id with a liquid testnet stored network',
    id: 'wpkh([73c5da0a/84h/1h/0h])tpubChainMismatch/0/*',
    network: 'liquidTestnet',
    xpub: 'tpubChainMismatch',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'Liquid testnet id with a Bitcoin testnet stored network',
    id: 'elwpkh([73c5da0a/84h/1h/0h])tpubChainMismatchTwo/0/*',
    network: 'bitcoinTestnet',
    xpub: 'tpubChainMismatchTwo',
    expected: _quarantined,
  ),
  const _Vector(
    description: '1h Bitcoin id without a suffix on a regtest network',
    id: 'wpkh([73c5da0a/84h/1h/0h])tpubMissingSuffix/0/*',
    network: 'bitcoinRegtest',
    xpub: 'tpubMissingSuffix',
    expected: _quarantined,
  ),
  const _Vector(
    description: '1h Bitcoin id with a regtest suffix on a testnet network',
    id: 'wpkh([73c5da0a/84h/1h/1h]):regtest',
    network: 'bitcoinTestnet',
    xpub: 'tpubSuffixMismatch',
    expected: _quarantined,
  ),
  const _Vector(
    description: '0h Bitcoin id with a regtest suffix',
    id: 'wpkh([73c5da0a/84h/0h/0h]):regtest',
    network: 'bitcoinRegtest',
    xpub: 'xpubRegtestMainnet',
    expected: _quarantined,
  ),
  const _Vector(
    description: '0h Bitcoin id with a regtest suffix on Bitcoin mainnet',
    id: 'wpkh([73c5da0a/84h/0h/1h]):regtest',
    network: 'bitcoinMainnet',
    xpub: 'xpubMainnetSuffix',
    expected: _quarantined,
  ),
  const _Vector(
    description: '1776h Liquid id with a regtest suffix',
    id: 'elwpkh([73c5da0a/84h/1776h/0h]):regtest',
    network: 'liquidRegtest',
    xpub: 'xpubLiquidRegtestMainnet',
    expected: _quarantined,
  ),
  const _Vector(
    description: '1776h Liquid id with a regtest suffix on liquid mainnet',
    id: 'elwpkh([73c5da0a/84h/1776h/1h]):regtest',
    network: 'liquidMainnet',
    xpub: 'xpubLiquidSuffix',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'Bitcoin signet stored network on a 1h id',
    id: 'wpkh([73c5da0a/84h/1h/0h])tpubSignet/0/*',
    network: 'bitcoinSignet',
    xpub: 'tpubSignet',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'Bitcoin signet stored network on a 0h id',
    id: 'wpkh([73c5da0a/84h/0h/0h])xpubSignet/0/*',
    network: 'bitcoinSignet',
    xpub: 'xpubSignet',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'id without an origin',
    id: 'not-a-descriptor',
    network: 'bitcoinMainnet',
    xpub: 'xpubMalformed',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'unsupported purpose',
    id: 'wpkh([73c5da0a/86h/0h/0h])xpubPurpose/0/*',
    network: 'bitcoinMainnet',
    xpub: 'xpubPurpose',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'unsupported coin type',
    id: 'wpkh([73c5da0a/84h/2h/0h])xpubCoinUnsupported/0/*',
    network: 'bitcoinMainnet',
    xpub: 'xpubCoinUnsupported',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'unsupported account grammar',
    id: 'wpkh([73c5da0a/84h/0h/account])xpubAccount/0/*',
    network: 'bitcoinMainnet',
    xpub: 'xpubAccount',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'origin missing the account component',
    id: 'wpkh([73c5da0a/84h/0h])xpubMissing/0/*',
    network: 'bitcoinMainnet',
    xpub: 'xpubMissing',
    expected: _quarantined,
  ),
  const _Vector(
    description: 'empty id',
    id: '',
    network: 'bitcoinMainnet',
    xpub: 'xpubEmpty',
    expected: _quarantined,
  ),
];

void main() {
  test('classifies the split-v1 vector table', () {
    final fixture = _Fixture(_vectors);
    addTearDown(fixture.close);

    final partition = readLegacyWalletPartition(fixture.database);

    expect(partition.classes, {
      for (final vector in _vectors) vector.id: vector.expected,
    });
    for (final vector in _vectors) {
      expect(
        partition.classes[vector.id],
        vector.expected,
        reason: vector.description,
      );
    }
    _expectPartitionInvariants(partition, fixture.database, _vectors);
  });

  test('repeats the same classification deterministically', () {
    final fixture = _Fixture(_vectors);
    addTearDown(fixture.close);

    final first = readLegacyWalletPartition(fixture.database);
    final second = readLegacyWalletPartition(fixture.database);

    expect(second.classes, first.classes);
    expect(second.admittedIds, first.admittedIds);
    expect(second.excludedIds, first.excludedIds);
    expect(second.quarantinedIds, first.quarantinedIds);
  });

  test('does not depend on source insertion order', () {
    final forwardFixture = _Fixture(_vectors);
    addTearDown(forwardFixture.close);
    final reverseFixture = _Fixture(_vectors.reversed.toList());
    addTearDown(reverseFixture.close);

    final forward = readLegacyWalletPartition(forwardFixture.database);
    final reverse = readLegacyWalletPartition(reverseFixture.database);

    expect(reverse.classes, forward.classes);
    expect(reverse.admittedIds, forward.admittedIds);
    expect(reverse.excludedIds, forward.excludedIds);
    expect(reverse.quarantinedIds, forward.quarantinedIds);
  });

  test('publishes unmodifiable map and id sets', () {
    final fixture = _Fixture(_vectors);
    addTearDown(fixture.close);
    final partition = readLegacyWalletPartition(fixture.database);

    expect(
      () => partition.classes['other'] = LegacyWalletClass.admittedMainnet,
      throwsUnsupportedError,
    );
    expect(() => partition.admittedIds.add('other'), throwsUnsupportedError);
    expect(() => partition.excludedIds.add('other'), throwsUnsupportedError);
    expect(() => partition.quarantinedIds.add('other'), throwsUnsupportedError);
  });

  test('refuses duplicate source ids', () {
    const id = 'wpkh([73c5da0a/84h/0h/0h])xpubDuplicate/0/*';
    final fixture = _Fixture([
      const _Vector(
        description: 'first duplicate',
        id: id,
        network: 'bitcoinMainnet',
        xpub: 'xpubDuplicate',
        expected: _admitted,
      ),
      const _Vector(
        description: 'second duplicate',
        id: id,
        network: 'bitcoinTestnet',
        xpub: 'xpubDuplicate',
        expected: _quarantined,
      ),
    ], primaryKey: false);
    addTearDown(fixture.close);

    expect(
      () => readLegacyWalletPartition(fixture.database),
      throwsFormatException,
    );
  });

  test('does not write to the source database', () {
    final fixture = _Fixture(_vectors);
    addTearDown(fixture.close);
    final before = _snapshot(fixture.database);
    final userVersion = fixture.database.userVersion;
    final schemaVersion = _schemaVersion(fixture.database);
    final updatedRows = fixture.database.updatedRows;

    final partition = readLegacyWalletPartition(fixture.database);

    expect(partition.classes.length, _vectors.length);
    expect(_snapshot(fixture.database), before);
    expect(fixture.database.userVersion, userVersion);
    expect(_schemaVersion(fixture.database), schemaVersion);
    expect(fixture.database.updatedRows, updatedRows);
  });
}

void _expectPartitionInvariants(
  LegacyWalletPartition partition,
  Database source,
  List<_Vector> vectors,
) {
  expect(partition.admittedIds, {
    for (final vector in vectors)
      if (vector.expected == LegacyWalletClass.admittedMainnet) vector.id,
  });
  expect(partition.excludedIds, {
    for (final vector in vectors)
      if (vector.expected == LegacyWalletClass.excludedNonMainnet) vector.id,
  });
  expect(partition.quarantinedIds, {
    for (final vector in vectors)
      if (vector.expected == LegacyWalletClass.quarantinedUnknown) vector.id,
  });

  expect(partition.admittedIds.intersection(partition.excludedIds), isEmpty);
  expect(partition.admittedIds.intersection(partition.quarantinedIds), isEmpty);
  expect(partition.excludedIds.intersection(partition.quarantinedIds), isEmpty);

  final union = {
    ...partition.admittedIds,
    ...partition.excludedIds,
    ...partition.quarantinedIds,
  };
  expect(union.length, partition.classes.length);
  expect(union.length, vectors.length);

  final sourceCount = source
      .select('SELECT COUNT(*) AS total FROM wallet_metadatas')
      .single['total'];
  expect(partition.classes.length, sourceCount);
}

int _schemaVersion(Database database) =>
    database.select('PRAGMA schema_version').single['schema_version'] as int;

List<String> _snapshot(Database database) => [
  for (final row in database.select(
    'SELECT id, network, xpub FROM wallet_metadatas ORDER BY id',
  ))
    [
      _stableValue(row['id']),
      _stableValue(row['network']),
      _stableValue(row['xpub']),
    ].join('\u0000'),
];

String _stableValue(Object? value) => value is Uint8List
    ? 'blob:${value.join(',')}'
    : '${value.runtimeType}:$value';
