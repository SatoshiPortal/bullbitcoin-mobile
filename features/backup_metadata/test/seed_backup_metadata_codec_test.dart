import 'dart:convert';
import 'dart:typed_data';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/setup.dart';
import 'package:backup_metadata/src/data/seed_backup_metadata_codec.dart';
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

Future<Uint8List> _prepare(BackupGroup group, BackupContent content) async {
  final prepared = (await _codec.prepare(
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
  test(
    'automatic file reservations do not invalidate other groups of the seed',
    () async {
      final group = _group();
      Future<PreparedBackup> prepare(List<BackupDerivation> records) async =>
          (await _codec.prepare(
            group,
            _content(derivations: records),
          ) as Ok<PreparedBackup, BackupMetadataFailure>).value;
      const automatic = BackupDerivation(
        path: "1608'/1'/123'",
        application: 'backup_data',
        status: 'active',
      );
      const money = BackupDerivation(
        path: "1608'/0'/123'",
        application: 'backup_money',
        status: 'active',
      );
      final original = await prepare(_children);
      final reserved = await prepare([..._children, automatic]);
      expect(reserved.digest, original.digest);
      expect(
        _decode(group, reserved.plaintext)?.derivations.map((d) => d.path),
        contains(automatic.path),
      );
      expect(
        (await prepare([..._children, money])).digest,
        isNot(original.digest),
      );
    },
  );

  test(
    'the offloaded preparation matches the pure function byte for byte',
    () async {
      final group = _group();
      const automatic = BackupDerivation(
        path: "1608'/1'/123'",
        application: 'backup_data',
        status: 'active',
      );
      // The second content takes the reservation-filtered digest branch.
      for (final content in [
        _content(derivations: _children),
        _content(derivations: [..._children, automatic]),
      ]) {
        final pure = prepareSeedBackupMetadata(group, content);
        final offloaded = await _codec.prepare(group, content);
        expect(pure, isA<Ok<PreparedBackup, BackupMetadataFailure>>());
        expect(offloaded, isA<Ok<PreparedBackup, BackupMetadataFailure>>());
        final direct =
            (pure as Ok<PreparedBackup, BackupMetadataFailure>).value;
        final isolated =
            (offloaded as Ok<PreparedBackup, BackupMetadataFailure>).value;
        expect(isolated.digest, direct.digest);
        expect(isolated.plaintext.length, direct.plaintext.length);
        expect(isolated.plaintext, orderedEquals(direct.plaintext));
      }
    },
  );

  test('silent public account remains in proprietary data', () async {
    const address =
        'tsp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3n';
    final source = _content();
    final bytes = await _prepare(
      _group(),
      BackupContent(
        labels: source.labels,
        wallets: source.wallets,
        derivations: source.derivations,
        silentAccount: const BackupSilentAccount(
          address: address,
          scanFloor: 100,
        ),
      ),
    );
    final document = _document(bytes);
    final bull = (document['proprietary'] as Map)['bull'] as Map;
    expect(bull['v'], 4);
    expect(bull['silent'], {'address': address, 'scan_floor': 100});
    expect(_decode(_group(), bytes)?.silentAccount?.address, address);
    expect(_decode(_group(), bytes)?.silentAccount?.scanFloor, 100);
    (bull['silent'] as Map)['scan_key'] = 'not allowed';
    expect(_codec.decode(_group(), _frame(document)), isA<Err>());
  });

  test('mainnet uses the BIP139 bitcoin network name', () async {
    const external =
        'wpkh(xpub661MyMwAqRbcEYS8w7XLSVeEsBXy79zSzH1J8vCdxAZningWLdN3zgtU6RpmZnd4aqWHHnM5UyKSsvyBgU61Xo1DJ8wYJfuTHfCzDdfJhT4/0/*)';
    const internal =
        'wpkh(xpub661MyMwAqRbcEYS8w7XLSVeEsBXy79zSzH1J8vCdxAZningWLdN3zgtU6RpmZnd4aqWHHnM5UyKSsvyBgU61Xo1DJ8wYJfuTHfCzDdfJhT4/1/*)';
    const wallet = BackupWallet(
      walletId: 'wallet',
      network: BitcoinNetwork.mainnet,
      scriptType: ScriptType.bip84,
      externalDescriptor: external,
      internalDescriptor: internal,
      watchOnly: false,
    );
    final group = _group(wallets: [wallet], network: BitcoinNetwork.mainnet);
    final content = BackupContent(
      labels: LabelsSnapshot(
        records: [],
        unattributedCount: 0,
        skippedCount: 0,
      ),
      wallets: [wallet],
      derivations: [],
    );
    final bytes = await _prepare(group, content);
    expect(_document(bytes)['network'], 'bitcoin');
    expect(_decode(group, bytes)?.wallets.single.externalDescriptor, external);
  });

  test(
    'BIP139 preserves duplicate labels and their account attribution',
    () async {
      final wallets = [
        _wallet(),
        _wallet(id: 'second', external: _internal, internal: _external),
      ];
      final group = _group(wallets: wallets);
      final records = [
        for (final id in ['wallet', 'second'])
          BackupLabelRecord(
            chain: BackupLabelChain.bitcoin,
            type: BackupLabelType.tx,
            ref: 'aa' * 32,
            label: id,
            walletId: id,
          ),
        BackupLabelRecord(
          chain: BackupLabelChain.liquid,
          type: BackupLabelType.tx,
          ref: 'aa' * 32,
          label: 'liquid',
          walletId: 'liquid',
        ),
      ];
      final content = BackupContent(
        labels: LabelsSnapshot(
          records: records,
          unattributedCount: 0,
          skippedCount: 0,
        ),
        wallets: wallets,
        derivations: _children,
      );
      final bytes = await _prepare(group, content);
      final doc = _document(bytes);
      expect(doc['version'], 'BIP139-1');
      expect(doc['network'], 'testnet3');
      expect(
        (doc['accounts'] as List).map((a) => (a as Map)['labels']),
        everyElement(hasLength(1)),
      );
      final restored = _decode(group, bytes)!.labels.records;
      expect(
        restored.map((r) => (r.chain, r.label, r.walletId)),
        containsAll([
          (BackupLabelChain.bitcoin, 'wallet', 'wallet'),
          (BackupLabelChain.bitcoin, 'second', 'second'),
          (BackupLabelChain.liquid, 'liquid', 'liquid'),
        ]),
      );
    },
  );

  test('reads an existing v1 Bull plaintext', () async {
    final doc = _document(
      await _prepare(_group(), _content(derivations: _children)),
    );
    final vendor = Map<String, dynamic>.from(
      (doc['proprietary'] as Map)['bull'] as Map,
    );
    vendor.remove('unattributed');
    vendor['v'] = 2;
    vendor['wallets'] = [
      {
        'id': 'wallet',
        'network': 'testnet',
        'script': 'bip84',
        'external': _external,
        'internal': _internal,
        'label': 'Savings',
        'birthday': '2026-11-21T00:00:00.000Z',
        'watch': false,
      },
    ];
    vendor['attribution'] = [
      {'type': 'output', 'ref': '${'bb' * 32}:1', 'wallet': 'wallet'},
    ];
    final legacy = {
      'bip329':
          '{"type":"tx","ref":"${'aa' * 32}","label":"rent"}\n'
          '{"type":"output","ref":"${'bb' * 32}:1","spendable":false}\n',
      'bull': vendor,
    };
    final result = _decode(_group(), _frame(legacy));
    expect(result?.labels.records, hasLength(3));
    expect(result?.derivations, hasLength(2));
  });

  test('reads a v5 backup carrying a hashcover counter and preserves other content', () async {
    const silentAddress =
        'tsp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3n';
    const hashcoverKey =
        '0123456789abcdef0123456789abcdef0123456789abcdef'
        '0123456789abcdef0123456789abcdef0123456789abcdef';
    const holder = 'abcdef0123456789abcdef0123456789';
    final group = _group();
    final source = _content(derivations: _children);
    for (final silentAccount in [
      null,
      const BackupSilentAccount(address: silentAddress, scanFloor: 42),
    ]) {
      final baseline = BackupContent(
        labels: source.labels,
        wallets: source.wallets,
        derivations: source.derivations,
        silentAccount: silentAccount,
      );
      final doc = _document(await _prepare(group, baseline));
      final bull = (doc['proprietary'] as Map)['bull'] as Map;
      bull['v'] = 5;
      bull['hashcover'] = {
        'key': hashcoverKey,
        'next_counter': 7,
        'holder': holder,
      };
      final restored = _decode(group, _frame(doc));
      expect(restored, isNotNull);
      if (restored != null) {
        expect(
          restored.labels.records.map(
            (r) => (
              r.chain,
              r.type,
              r.ref,
              r.label,
              r.origin,
              r.spendable,
              r.walletId,
            ),
          ),
          unorderedEquals(
            baseline.labels.records.map(
              (r) => (
                r.chain,
                r.type,
                r.ref,
                r.label,
                r.origin,
                r.spendable,
                r.walletId,
              ),
            ),
          ),
        );
        expect(
          restored.wallets.single.walletId,
          baseline.wallets.single.walletId,
        );
        expect(restored.wallets.single.label, baseline.wallets.single.label);
        expect(
          restored.wallets.single.birthday,
          baseline.wallets.single.birthday,
        );
        expect(
          restored.wallets.single.externalDescriptor,
          baseline.wallets.single.externalDescriptor,
        );
        expect(
          restored.wallets.single.internalDescriptor,
          baseline.wallets.single.internalDescriptor,
        );
        expect(
          restored.derivations.map(
            (d) => (d.path, d.application, d.status, d.alias),
          ),
          baseline.derivations.map(
            (d) => (d.path, d.application, d.status, d.alias),
          ),
        );
        expect(restored.silentAccount?.address, silentAccount?.address);
        expect(restored.silentAccount?.scanFloor, silentAccount?.scanFloor);
        expect(restored.excluded, 0);
      }
    }
  });

  test('rejects Liquid attribution outside the local Liquid wallets', () async {
    final group = _group();
    final doc = _document(await _prepare(group, _content()));
    final bull = (doc['proprietary'] as Map)['bull'] as Map;
    final liquid = (bull['liquid'] as List).single as Map;
    liquid['wallet'] = 'wallet';
    expect(_codec.decode(group, _frame(doc)), isA<Err>());
    liquid['wallet'] = 'other-liquid';
    expect(_codec.decode(group, _frame(doc)), isA<Err>());
  });

  test('two Liquid records naming one item keep one canonical order', () async {
    // Same chain, type and reference: every key the writer sorts on today.
    // Only the text and the owning wallet differ, and the plaintext must not
    // depend on the order the caller happened to hand them over.
    final rent = BackupLabelRecord(
      chain: BackupLabelChain.liquid,
      type: BackupLabelType.tx,
      ref: 'aa' * 32,
      label: 'rent',
      walletId: 'liquid',
    );
    final coffee = BackupLabelRecord(
      chain: BackupLabelChain.liquid,
      type: BackupLabelType.tx,
      ref: 'aa' * 32,
      label: 'coffee',
      walletId: 'liquid-two',
    );
    final wallets = [_wallet()];
    final group = BackupGroup(
      id: 'group',
      displayName: 'Group',
      network: BitcoinNetwork.testnet,
      bitcoinWalletIds: const ['wallet'],
      liquidWalletIds: const ['liquid', 'liquid-two'],
      bitcoinPublicDescriptors: const [_external, _internal],
      seedBackupVerified: true,
      wallets: wallets,
      secretReference: '01234567',
    );
    Future<PreparedBackup> prepare(List<BackupLabelRecord> records) async =>
        (await _codec.prepare(
          group,
          BackupContent(
            labels: LabelsSnapshot(
              records: records,
              unattributedCount: 0,
              skippedCount: 0,
            ),
            wallets: wallets,
            derivations: const [],
          ),
        ) as Ok<PreparedBackup, BackupMetadataFailure>).value;
    final forward = await prepare([rent, coffee]);
    final reverse = await prepare([coffee, rent]);
    expect(forward.digest, reverse.digest);
    expect(forward.plaintext, orderedEquals(reverse.plaintext));
  });

  test('unattributed Bitcoin labels stay outside every account', () async {
    final doc = _document(await _prepare(_group(), _content()));
    final account = (doc['accounts'] as List).single as Map;
    final labels = account['labels'] as List;
    expect(labels, hasLength(1));
    expect((labels.single as Map)['type'], 'output');
    final bull = (doc['proprietary'] as Map)['bull'] as Map;
    expect((bull['unattributed'] as List).single['label'], 'rent');
    final restored = _decode(_group(), _frame(doc));
    expect(
      restored?.labels.records.singleWhere((r) => r.label == 'rent').walletId,
      isNull,
    );
  });

  test('a group without Bitcoin accounts keeps the Bull plaintext', () async {
    final group = BackupGroup(
      id: 'group',
      displayName: 'Group',
      network: BitcoinNetwork.testnet,
      bitcoinWalletIds: ['legacy'],
      liquidWalletIds: ['liquid'],
      bitcoinPublicDescriptors: ['legacy'],
      seedBackupVerified: true,
      secretReference: '01234567',
    );
    final content = BackupContent(
      labels: LabelsSnapshot(
        records: [
          BackupLabelRecord(
            chain: BackupLabelChain.liquid,
            type: BackupLabelType.tx,
            ref: 'aa' * 32,
            label: 'liquid',
            walletId: 'liquid',
          ),
        ],
        unattributedCount: 0,
        skippedCount: 0,
      ),
      wallets: [],
      derivations: _children,
    );
    final bytes = await _prepare(group, content);
    expect(_document(bytes).keys, unorderedEquals(['bip329', 'bull']));
    expect(_decode(group, bytes)?.labels.records.single.walletId, 'liquid');
    expect(_decode(group, bytes)?.derivations, hasLength(2));
  });

  test(
    'a group round-trips labels, freezes, accounts and the registry',
    () async {
      final group = _group();
      final bytes = await _prepare(group, _content(derivations: _children));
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
    },
  );

  test(
    'a wallet without any Bitcoin label is encrypted and read back',
    () async {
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

      final bytes = await _prepare(group, empty);
      final restored = _decode(group, bytes);

      expect(restored?.labels.records, isEmpty);
      expect(restored?.wallets.single.label, 'Savings');
    },
  );

  test(
    'the digest follows the content, not the order of its records',
    () async {
      final group = _group();
      Future<String> digest(BackupContent content) async =>
          (await _codec.prepare(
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
      expect(await digest(reversed), await digest(base));
      expect(
        await digest(_content(label: 'Other')),
        isNot(await digest(_content())),
      );
      expect(await digest(_content()), isNot(await digest(base)));
    },
  );

  for (final language in [
    Language.simplifiedChinese,
    Language.traditionalChinese,
  ]) {
    test('a ${language.label} phrase with no separator never reaches the '
        'decrypted archive', () async {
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
      final text = jsonEncode(_document(await _prepare(group, clean)));
      expect(text, isNot(contains(phrase)));
      expect(text, contains('rent'));
    });
  }

  test(
    'the decrypted plaintext holds a closed set of fields and no secret',
    () async {
      final group = _group();
      final bytes = await _prepare(group, _content(derivations: _children));
      final root = _document(bytes);
      expect(
        root.keys,
        unorderedEquals(['version', 'network', 'accounts', 'proprietary']),
      );
      final text = jsonEncode(root);
      expect(text, isNot(contains('prv')));
      expect(text, isNot(contains('mnemonic')));
      expect(text, isNot(contains('ct(')));
      expect(text, contains(_key));

      final document = (root['proprietary'] as Map)['bull'] as Map;
      expect(
        document.keys,
        unorderedEquals(['v', 'kind', 'liquid', 'unattributed', 'derivations']),
      );
      final account = (root['accounts'] as List).single as Map;
      expect(account['type'], 'multi_bip380');
      expect(account['descriptor'], [_external, _internal]);
      expect((account['labels'] as List), hasLength(1));
      expect(
        ((account['proprietary'] as Map)['bull'] as Map).keys,
        unorderedEquals(['id', 'script', 'birthday']),
      );
      expect(
        (document['derivations'] as List).first.keys,
        unorderedEquals(['path', 'application', 'status', 'alias']),
      );
    },
  );

  test('a file of another group, kind or network is not this group\'s', () async {
    final bytes = await _prepare(_group(), _content());
    // An authenticated archive still has to match the local wallet.
    const other =
        'wpkh(xpub661MyMwAqRbcEYS8w7XLSVeEsBXy79zSzH1J8vCdxAZningWLdN3zgtU6RpmZnd4aqWHHnM5UyKSsvyBgU61Xo1DJ8wYJfuTHfCzDdfJhT4)';
    expect(_decode(_group(wallets: [_wallet(external: other)]), bytes), isNull);
    expect(_decode(_group(network: BitcoinNetwork.regtest), bytes), isNull);
    // A watch-only group cannot restore the archive.
    expect(_decode(_group(secretReference: null), bytes), isNull);
    expect(
      await _codec.prepare(
        _group(secretReference: null),
        _content(watchOnly: true),
      ),
      isA<Err>(),
    );
  });

  test('a damaged or truncated envelope never decodes', () async {
    final group = _group();
    final bytes = await _prepare(group, _content());
    final flipped = Uint8List.fromList(bytes)..[bytes.length - 3] ^= 1;
    final damaged = _codec.decode(group, flipped);
    expect(damaged.fold((value) => value, (_) => null), isNull);
    final truncated = _codec.decode(
      group,
      Uint8List.sublistView(bytes, 0, bytes.length ~/ 2),
    );
    expect(truncated.fold((value) => value, (_) => null), isNull);
  });

  test('export rejects mismatched accounts and private descriptors', () async {
    expect(
      await _codec.prepare(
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
      await _codec.prepare(
        _group(wallets: wallets),
        _content(wallets: wallets),
      ),
      isA<Err<PreparedBackup, BackupMetadataFailure>>(),
    );
  });

  group('the reader is closed', () {
    Future<Map<String, dynamic>> base() async =>
        _document(await _prepare(_group(), _content(derivations: _children)));
    for (final field in ['liquid', 'derivations']) {
      test('rejects an unknown field in $field', () async {
        final doc = await base();
        final vendor = (doc['proprietary'] as Map)['bull'] as Map;
        final record = (vendor[field] as List).first as Map;
        record['extra'] = 1;
        expect(_codec.decode(_group(), _frame(doc)), isA<Err>());
      });
    }

    test(
      'rejects unknown and missing fields, versions and malformed records',
      () async {
        for (final edit in <void Function(Map<String, dynamic>)>[
          (doc) => doc['extra'] = 1,
          (doc) =>
              ((doc['proprietary'] as Map)['bull'] as Map).remove('liquid'),
          (doc) => ((doc['proprietary'] as Map)['bull'] as Map)['v'] = 4,
          (doc) => ((doc['proprietary'] as Map)['bull'] as Map)['derivations'] =
              'invalid',
          (doc) => ((doc['accounts'] as List).first as Map)['labels'] = [
            {'extra': 1},
          ],
        ]) {
          final doc = await base();
          edit(doc);
          expect(_codec.decode(_group(), _frame(doc)), isA<Err>());
        }
      },
    );

    test('the writer refuses content that was not sanitized', () async {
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
        await _codec.prepare(_group(), unsafe),
        isA<Err<PreparedBackup, BackupMetadataFailure>>(),
      );
    });
  });

  test('a file belongs to a group only when every descriptor pair matches', () async {
    final bytes = await _prepare(_group(), _content());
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
