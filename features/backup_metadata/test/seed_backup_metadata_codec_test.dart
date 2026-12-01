import 'dart:convert';
import 'dart:typed_data';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/setup.dart';
import 'package:backup_metadata/src/domain/content_sanitizer.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart';

const _key =
    'tpubDC5FSnBiZDMmhiuCmWAYsLwgLYrrT9rAqvTySfuCCrgsWz8wxMXUS9Tb9iVMvcRbvFcAHGkMD5Kx8koh4GquNGNTfohfk7pgjhaPCdXpoba';
const _external = 'wpkh([d34db33f/84h/1h/0h]$_key/0/*)';
const _internal = 'wpkh([d34db33f/84h/1h/0h]$_key/1/*)';
const _codec = SeedBackupMetadataCodec();

BackupWallet _wallet({
  String id = 'wallet',
  String external = _external,
  String internal = _internal,
  String? label = 'Savings',
  bool watchOnly = false,
}) => BackupWallet(
  walletId: id,
  network: BitcoinNetwork.testnet,
  scriptType: ScriptType.bip84,
  externalDescriptor: external,
  internalDescriptor: internal,
  watchOnly: watchOnly,
  label: label,
  birthday: DateTime.utc(2026, 11, 21),
);

BackupGroup _group({
  String? secretReference = '01234567',
  List<BackupWallet>? wallets,
  BitcoinNetwork network = BitcoinNetwork.testnet,
}) {
  final accounts = wallets ?? [_wallet(watchOnly: secretReference == null)];
  return BackupGroup(
    id: 'group',
    displayName: 'Group',
    network: network,
    bitcoinWalletIds: [for (final wallet in accounts) wallet.walletId],
    liquidWalletIds: ['liquid'],
    bitcoinPublicDescriptors: [
      for (final wallet in accounts) ...[
        wallet.externalDescriptor,
        wallet.internalDescriptor,
      ],
    ],
    seedBackupVerified: true,
    wallets: accounts,
    secretReference: secretReference,
  );
}

BackupContent _content({
  List<BackupDerivation> derivations = const [],
  String? label = 'Savings',
  bool watchOnly = false,
  List<BackupWallet>? wallets,
}) => BackupContent(
  labels: LabelsSnapshot(
    records: [
      BackupLabelRecord(
        chain: BackupLabelChain.bitcoin,
        type: BackupLabelType.tx,
        ref: 'aa' * 32,
        label: 'rent',
      ),
      BackupLabelRecord(
        chain: BackupLabelChain.bitcoin,
        type: BackupLabelType.output,
        ref: '${'bb' * 32}:1',
        spendable: false,
        walletId: 'wallet',
      ),
      BackupLabelRecord(
        chain: BackupLabelChain.liquid,
        type: BackupLabelType.addr,
        ref: 'lq1addr',
        label: 'liquid coffee',
        walletId: 'liquid',
      ),
    ],
    unattributedCount: 0,
    skippedCount: 0,
  ),
  wallets: wallets ?? [_wallet(label: label, watchOnly: watchOnly)],
  derivations: derivations,
);

const _children = [
  BackupDerivation(
    path: "128169'/32'/0'",
    application: 'hex',
    status: 'active',
    alias: 'one',
  ),
  BackupDerivation(
    path: "128169'/32'/4'",
    application: 'hex',
    status: 'revoked',
  ),
];

Uint8List _prepare(BackupGroup group, BackupContent content) {
  final prepared = (_codec.prepare(
    group,
    content,
  ) as Ok<PreparedBackup, BackupMetadataFailure>).value;
  return prepared.plaintext;
}

BackupContent? _decode(BackupGroup group, Uint8List bytes) {
  final result = _codec.decode(group, bytes);
  expect(result, isA<Ok<BackupContent?, BackupMetadataFailure>>());
  return (result as Ok<BackupContent?, BackupMetadataFailure>).value;
}

Map<String, dynamic> _document(Uint8List frame) {
  final length = ByteData.sublistView(frame).getUint32(0);
  return jsonDecode(utf8.decode(frame.sublist(4, 4 + length)))
      as Map<String, dynamic>;
}

Uint8List _frame(Map<String, dynamic> document) {
  final bytes = utf8.encode(jsonEncode(document));
  var size = 256;
  while (size < bytes.length + 4) {
    size *= 2;
  }
  final framed = Uint8List(size)..setRange(4, bytes.length + 4, bytes);
  ByteData.sublistView(framed).setUint32(0, bytes.length);
  return framed;
}

void main() {
  test('a group round-trips labels, freezes, accounts and the registry', () {
    final group = _group();
    final bytes = _prepare(group, _content(derivations: _children));
    final decoded = _decode(group, bytes);

    expect(decoded, isNotNull);
    final records = decoded!.labels.records;
    expect(records, hasLength(3));
    final freeze = records.singleWhere((record) => record.spendable == false);
    expect(freeze.walletId, 'wallet');
    expect(freeze.type, BackupLabelType.output);
    final liquid = records.singleWhere(
      (record) => record.chain == BackupLabelChain.liquid,
    );
    expect((liquid.label, liquid.walletId), ('liquid coffee', 'liquid'));
    final wallet = decoded.wallets.single;
    expect(wallet.externalDescriptor, _external);
    expect(wallet.internalDescriptor, _internal);
    expect(wallet.label, 'Savings');
    expect(wallet.birthday, DateTime.utc(2026, 11, 21));
    expect(wallet.watchOnly, isFalse);
    expect(
      decoded.derivations.map(
        (child) => (child.path, child.status, child.alias),
      ),
      [
        ("128169'/32'/0'", 'active', 'one'),
        ("128169'/32'/4'", 'revoked', null),
      ],
    );
  });

  test('a wallet without any Bitcoin label is encrypted and read back', () {
    final group = _group();
    final empty = BackupContent(
      labels: LabelsSnapshot(
        records: const [],
        unattributedCount: 0,
        skippedCount: 0,
      ),
      wallets: [_wallet()],
      derivations: const [],
    );

    final bytes = _prepare(group, empty);
    final restored = _decode(group, bytes);

    expect(restored?.labels.records, isEmpty);
    expect(restored?.wallets.single.label, 'Savings');
  });

  test('the digest follows the content, not the order of its records', () {
    final group = _group();
    String digest(BackupContent content) => (_codec.prepare(
      group,
      content,
    ) as Ok<PreparedBackup, BackupMetadataFailure>).value.digest;
    final base = _content(derivations: _children);
    final reversed = BackupContent(
      labels: LabelsSnapshot(
        records: base.labels.records.reversed.toList(),
        unattributedCount: 0,
        skippedCount: 0,
      ),
      wallets: base.wallets,
      derivations: base.derivations.reversed.toList(),
    );
    expect(digest(reversed), digest(base));
    expect(digest(_content(label: 'Other')), isNot(digest(_content())));
    expect(digest(_content()), isNot(digest(base)));
  });

  for (final language in [
    Language.simplifiedChinese,
    Language.traditionalChinese,
  ]) {
    test('a ${language.label} phrase with no separator never reaches the '
        'decrypted archive', () {
      final phrase = Mnemonic(List.filled(16, 0), language).words.join();
      final group = _group();
      final dirty = BackupContent(
        labels: LabelsSnapshot(
          records: [
            BackupLabelRecord(
              chain: BackupLabelChain.bitcoin,
              type: BackupLabelType.tx,
              ref: 'aa' * 32,
              label: phrase,
            ),
            BackupLabelRecord(
              chain: BackupLabelChain.bitcoin,
              type: BackupLabelType.tx,
              ref: 'cc' * 32,
              label: 'rent',
            ),
          ],
          unattributedCount: 0,
          skippedCount: 0,
        ),
        wallets: [_wallet(label: phrase)],
        derivations: [
          BackupDerivation(
            path: "128169'/32'/0'",
            application: 'hex',
            status: 'active',
            alias: phrase,
          ),
        ],
      );
      final clean = sanitizeContent(dirty);
      expect(clean.excluded, 3);
      final text = jsonEncode(_document(_prepare(group, clean)));
      expect(text, isNot(contains(phrase)));
      expect(text, contains('rent'));
    });
  }

  test(
    'the decrypted plaintext holds a closed set of fields and no secret',
    () {
      final group = _group();
      final bytes = _prepare(group, _content(derivations: _children));
      final root = _document(bytes);
      expect(root.keys, unorderedEquals(['bip329', 'bull']));
      final text = jsonEncode(root);
      expect(text, isNot(contains('prv')));
      expect(text, isNot(contains('mnemonic')));
      expect(text, isNot(contains('ct(')));
      expect(text, contains(_key));

      final document = root['bull'] as Map;
      expect(
        document.keys,
        unorderedEquals([
          'v',
          'kind',
          'liquid',
          'attribution',
          'wallets',
          'derivations',
        ]),
      );
      expect(
        (document['wallets'] as List).single.keys,
        unorderedEquals([
          'id',
          'network',
          'script',
          'external',
          'internal',
          'label',
          'birthday',
          'watch',
        ]),
      );
      expect(
        (document['derivations'] as List).first.keys,
        unorderedEquals(['path', 'application', 'status', 'alias']),
      );
    },
  );

  test('a file of another group, kind or network is not this group\'s', () {
    final bytes = _prepare(_group(), _content());
    // An authenticated archive still has to match the local wallet.
    const other =
        'wpkh(xpub661MyMwAqRbcEYS8w7XLSVeEsBXy79zSzH1J8vCdxAZningWLdN3zgtU6RpmZnd4aqWHHnM5UyKSsvyBgU61Xo1DJ8wYJfuTHfCzDdfJhT4)';
    expect(_decode(_group(wallets: [_wallet(external: other)]), bytes), isNull);
    expect(_decode(_group(network: BitcoinNetwork.regtest), bytes), isNull);
    // A watch-only group cannot restore the archive.
    expect(_decode(_group(secretReference: null), bytes), isNull);
    expect(
      _codec.prepare(_group(secretReference: null), _content(watchOnly: true)),
      isA<Err>(),
    );
  });

  test('a damaged or truncated envelope never decodes', () {
    final group = _group();
    final bytes = _prepare(group, _content());
    final flipped = Uint8List.fromList(bytes)..[bytes.length - 3] ^= 1;
    final damaged = _codec.decode(group, flipped);
    expect(damaged.fold((value) => value, (_) => null), isNull);
    final truncated = _codec.decode(
      group,
      Uint8List.sublistView(bytes, 0, bytes.length ~/ 2),
    );
    expect(truncated.fold((value) => value, (_) => null), isNull);
  });

  test('export rejects mismatched accounts and private descriptors', () {
    expect(
      _codec.prepare(
        _group(
          wallets: [_wallet(external: _internal, internal: _external)],
        ),
        _content(),
      ),
      isA<Err<PreparedBackup, BackupMetadataFailure>>(),
      reason: 'the group does not own the archived account',
    );
    const private =
        'wpkh(tprv8ZgxMBicQKsPd4cSWHRBwJt5ZjFAq6mY2dP7wK4rWjYaXvNf5wB8m5nQ3Zk2cXrZ4Yk9T6bL1Vh7Q2c8dFgHj3KmNpQrStUvWxYz1A2B3C4D5E6F7G8/0/*)';
    final wallets = [_wallet(external: private)];
    expect(
      _codec.prepare(_group(wallets: wallets), _content(wallets: wallets)),
      isA<Err<PreparedBackup, BackupMetadataFailure>>(),
    );
  });

  group('the reader is closed', () {
    Map<String, dynamic> base() =>
        _document(_prepare(_group(), _content(derivations: _children)));
    for (final field in ['wallets', 'attribution', 'liquid', 'derivations']) {
      test('rejects an unknown field in $field', () {
        final doc = base();
        final vendor = doc['bull'] as Map;
        final record = (vendor[field] as List).first as Map;
        record['extra'] = 1;
        expect(_codec.decode(_group(), _frame(doc)), isA<Err>());
      });
    }

    test(
      'rejects unknown and missing fields, versions and malformed records',
      () {
        for (final edit in <void Function(Map<String, dynamic>)>[
          (doc) => doc['extra'] = 1,
          (doc) => (doc['bull'] as Map).remove('wallets'),
          (doc) => (doc['bull'] as Map)['v'] = 3,
          (doc) => (doc['bull'] as Map)['derivations'] = 'invalid',
          (doc) => doc['bip329'] = '{"extra":1}\n',
        ]) {
          final doc = base();
          edit(doc);
          expect(_codec.decode(_group(), _frame(doc)), isA<Err>());
        }
      },
    );

    test('the writer refuses content that was not sanitized', () {
      final unsafe = BackupContent(
        labels: LabelsSnapshot(
          records: [
            BackupLabelRecord(
              chain: BackupLabelChain.bitcoin,
              type: BackupLabelType.tx,
              ref: 'aa' * 32,
              label:
                  'abandon abandon abandon abandon abandon abandon '
                  'abandon abandon abandon abandon abandon about',
            ),
          ],
          unattributedCount: 0,
          skippedCount: 0,
        ),
        wallets: [_wallet()],
        derivations: const [],
      );
      expect(
        _codec.prepare(_group(), unsafe),
        isA<Err<PreparedBackup, BackupMetadataFailure>>(),
      );
    });
  });

  test('a file belongs to a group only when every descriptor pair matches', () {
    final bytes = _prepare(_group(), _content());
    expect(_decode(_group(), bytes), isNotNull);
    // One more key in the group: sharing a descriptor is not a match.
    const extra =
        'wpkh(xpub661MyMwAqRbcEYS8w7XLSVeEsBXy79zSzH1J8vCdxAZningWLdN3zgtU6RpmZnd4aqWHHnM5UyKSsvyBgU61Xo1DJ8wYJfuTHfCzDdfJhT4)';
    expect(
      _decode(
        _group(
          wallets: [
            _wallet(),
            _wallet(id: 'extra', external: extra),
          ],
        ),
        bytes,
      ),
      isNull,
    );
    expect(() => _group(wallets: []), throwsArgumentError);
    expect(
      _decode(
        _group(
          wallets: [_wallet(external: _internal, internal: _external)],
        ),
        bytes,
      ),
      isNull,
    );
    expect(canonicalDescriptor('$_external#abcd1234'), _external);
  });
}
