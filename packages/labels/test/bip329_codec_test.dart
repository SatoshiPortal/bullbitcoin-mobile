import 'dart:convert';

import 'package:labels/src/domain/label_entity.dart';
import 'package:labels/src/domain/primitive/label_system.dart';
import 'package:labels/src/domain/primitive/label_type.dart';
import 'package:labels/src/data/bip329_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final codec = Bip329LabelsCodec();

  // A real single-key Bitcoin-testnet wallet origin (wallet.id => origin).
  const walletId = 'wpkh([0f36572d/84h/1h/0h])';
  const bip329Origin = '[0f36572d/84h/1h/0h]';
  final txId = 'a' * 64;
  final ref = '$txId:0';

  List<Map<String, dynamic>> lines(String jsonl) => jsonl
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .map((l) => jsonDecode(l) as Map<String, dynamic>)
      .toList();

  group('encode — freeze projected onto spendable', () {
    test(
      'regtest exports the derivation origin without its internal suffix',
      () {
        final encoded = codec.encode(
          const [],
          frozen: [(walletId: '$walletId:regtest', txId: txId, vout: 0)],
        );
        expect(lines(encoded).single['origin'], bip329Origin);
        expect(encoded, isNot(contains(':regtest')));
        expect(codec.decode(encoded).frozen.single.walletId, walletId);
      },
    );

    test(
      'frozen-but-unlabeled coin → bare output record (spendable:false)',
      () {
        final jsonl = codec.encode(
          const [],
          frozen: [(walletId: walletId, txId: txId, vout: 0)],
        );

        final record = lines(jsonl).single;
        expect(record['type'], 'output');
        expect(record['ref'], ref);
        expect(record['label'], '');
        expect(record['spendable'], false);
        expect(record['origin'], bip329Origin);
      },
    );

    test('a non-output label is emitted unchanged alongside freezes', () {
      final jsonl = codec.encode(
        [
          LabelEntity(
            id: 1,
            type: LabelType.transaction,
            reference: txId,
            label: 'coffee',
          ),
        ],
        frozen: [(walletId: walletId, txId: txId, vout: 0)],
      );

      final records = lines(jsonl);
      expect(records, hasLength(2));
      expect(records.firstWhere((r) => r['type'] == 'tx')['label'], 'coffee');
      expect(
        records.firstWhere((r) => r['type'] == 'output')['spendable'],
        false,
      );
    });

    test(
      'unparseable wallet origin → record without origin (still frozen)',
      () {
        final jsonl = codec.encode(
          const [],
          // A multisig-ish id we cannot reduce to a single key origin.
          frozen: const [(walletId: 'multi(...)', txId: 'abcd', vout: 1)],
        );
        final record = lines(jsonl).single;
        expect(record['spendable'], false);
        expect(record['origin'], isNull);
      },
    );

    test('a frozen labelled output keeps its text and its own origin', () {
      final jsonl = codec.encode(
        [
          LabelEntity(
            id: 1,
            type: LabelType.output,
            reference: ref,
            label: 'rent',
            origin: bip329Origin,
          ),
        ],
        frozen: [(walletId: walletId, txId: txId, vout: 0)],
      );
      final record = lines(jsonl).single;
      expect(record['label'], 'rent');
      expect(record['spendable'], false);
      expect(record['origin'], bip329Origin);
      // The freeze rides on the labelled record: no duplicate marker.
      expect(codec.decode(jsonl).frozen, [
        (walletId: walletId, txId: txId, vout: 0),
      ]);
    });
    test('a freeze of another wallet never moves the label', () {
      const other = 'wpkh([11111111/84h/1h/0h])';
      final jsonl = codec.encode(
        [
          LabelEntity(
            id: 1,
            type: LabelType.output,
            reference: ref,
            label: 'rent',
            origin: bip329Origin,
          ),
        ],
        frozen: [(walletId: other, txId: txId, vout: 0)],
      );
      final records = lines(jsonl);
      expect(records, hasLength(2));
      expect(records[0]['label'], 'rent');
      expect(records[0]['origin'], bip329Origin);
      // Another wallet's freeze does not mark this label's output frozen.
      expect(records[0]['spendable'], isNull);
      expect(records[1]['label'], '');
      expect(records[1]['origin'], '[11111111/84h/1h/0h]');
      expect(records[1]['spendable'], false);
      // The text stays on the wallet that annotated it; only the other
      // wallet's freeze comes back.
      final decoded = codec.decode(jsonl);
      expect(decoded.labels.single.origin, bip329Origin);
      expect(decoded.frozen, [
        (walletId: 'wpkh([11111111/84h/1h/0h])', txId: txId, vout: 0),
      ]);
    });
    test('two labelled attributions keep their own freeze state', () {
      const otherOrigin = '[11111111/84h/1h/0h]';
      const otherWallet = 'wpkh([11111111/84h/1h/0h])';
      final jsonl = codec.encode(
        [
          LabelEntity(
            id: 1,
            type: LabelType.output,
            reference: ref,
            label: 'rent',
            origin: bip329Origin,
          ),
          LabelEntity(
            id: 2,
            type: LabelType.output,
            reference: ref,
            label: 'rent',
            origin: otherOrigin,
          ),
        ],
        frozen: [(walletId: otherWallet, txId: txId, vout: 0)],
      );
      final records = lines(jsonl);
      expect(records, hasLength(2));
      expect(records[0]['spendable'], isNull);
      expect(records[1]['spendable'], false);
      final decoded = codec.decode(jsonl);
      expect(decoded.labels, hasLength(2));
      expect(decoded.labels.map((label) => label.origin).toSet(), {
        bip329Origin,
        otherOrigin,
      });
      expect(decoded.frozen, [(walletId: otherWallet, txId: txId, vout: 0)]);
    });
    test('origin is omitted when it would not round-trip (Liquid-testnet)', () {
      // [fp/84h/1h/0h] can't disambiguate Liquid-testnet from Bitcoin-testnet,
      // so emitting it would re-import as the wrong wallet. Emit none instead.
      final jsonl = codec.encode(
        const [],
        frozen: const [
          (walletId: 'elwpkh([0f36572d/84h/1h/0h])', txId: 'abcd', vout: 0),
        ],
      );
      final record = lines(jsonl).single;
      expect(record['spendable'], false);
      expect(record['origin'], isNull);
    });

    test('a Bitcoin-mainnet origin round-trips exactly', () {
      const mainnetId = 'wpkh([0f36572d/84h/0h/0h])';
      final jsonl = codec.encode(
        const [],
        frozen: [(walletId: mainnetId, txId: txId, vout: 0)],
      );
      expect(lines(jsonl).single['origin'], '[0f36572d/84h/0h/0h]');
      expect(codec.decode(jsonl).frozen, [
        (walletId: mainnetId, txId: txId, vout: 0),
      ]);
    });
  });

  group('decode — freeze travels as a separate channel', () {
    String freezeWithOrigin(String origin) => jsonEncode({
      'type': 'output',
      'ref': ref,
      'label': '',
      'spendable': false,
      'origin': origin,
    });

    test(
      'canonicalizes supported origins to the historical default account',
      () {
        for (final (origin, expected) in [
          ('[AbCd/44h/0h/0h]', 'pkh([AbCd/44h/0h/0h])'),
          ("[AbCd/49'/1776'/7']", 'elsh(wpkh([AbCd/49h/1776h/0h]))'),
          (bip329Origin, walletId),
        ]) {
          final decoded = codec.decode(freezeWithOrigin(origin));
          expect(decoded.frozen.single.walletId, expected, reason: origin);
        }
      },
    );

    test('keeps freezes with unsupported origins unattributed', () {
      for (final origin in [
        '[aabbccdd/84h/2h/0h]',
        '[aabbccdd/84h/60h/0h]',
        '[aabbccdd/84h/501h/0h]',
        '[aabbccdd/84h/1777h/0h]',
        '[aabbccdd/84h/x/0h]',
        '[aabbccdd/86h/0h/0h]',
      ]) {
        final decoded = codec.decode(freezeWithOrigin(origin));
        expect(decoded.frozen, [
          (walletId: null, txId: txId, vout: 0),
        ], reason: origin);
      }
    });

    test('round-trips a wallet-attributed freeze (origin reconstructed)', () {
      final jsonl = codec.encode(
        const [],
        frozen: [(walletId: walletId, txId: txId, vout: 0)],
      );

      final decoded = codec.decode(jsonl);
      expect(decoded.labels, isEmpty);
      expect(decoded.frozen, [(walletId: walletId, txId: txId, vout: 0)]);
    });

    test(
      'spendable:false without origin → unattributed freeze (walletId null)',
      () {
        final jsonl =
            '{"type":"output","ref":"$ref","label":"","spendable":false}';

        final decoded = codec.decode(jsonl);
        expect(decoded.labels, isEmpty);
        expect(decoded.frozen, [(walletId: null, txId: txId, vout: 0)]);
      },
    );

    test('a frozen output that also has a label yields both channels', () {
      final jsonl =
          '{"type":"output","ref":"$ref","label":"savings","spendable":false}';

      final decoded = codec.decode(jsonl);
      expect(decoded.frozen, [(walletId: null, txId: txId, vout: 0)]);
      expect(decoded.labels, hasLength(1));
      expect(decoded.labels.single.label, 'savings');
      expect(decoded.labels.single.type, LabelType.output);
    });

    test('spendable:true output is a label, not a freeze', () {
      final jsonl =
          '{"type":"output","ref":"$ref","label":"rent","spendable":true}';

      final decoded = codec.decode(jsonl);
      expect(decoded.frozen, isEmpty);
      expect(decoded.labels.single.label, 'rent');
    });

    test('output label without spendable imports as a label, not a freeze', () {
      // BIP329 marks spendable optional; a third-party file (e.g. Sparrow) that
      // labels an output without freezing it must import cleanly — under
      // bip329_labels < 2.0.0 this threw and aborted the whole import.
      final jsonl = '{"type":"output","ref":"$ref","label":"coffee"}';

      final decoded = codec.decode(jsonl);
      expect(decoded.frozen, isEmpty);
      expect(decoded.labels.single.label, 'coffee');
      expect(decoded.labels.single.type, LabelType.output);
    });

    test('malformed or impossible outpoints are dropped (no freeze)', () {
      final jsonl = [
        '{"type":"output","ref":"$txId:-1","label":"","spendable":false}',
        '{"type":"output","ref":"$txId:x","label":"","spendable":false}',
        '{"type":"output","ref":"no-colon","label":"","spendable":false}',
      ].join('\n');

      final decoded = codec.decode(jsonl);
      expect(decoded.frozen, isEmpty);
      expect(decoded.labels, isEmpty);
    });
  });

  group('system labels', () {
    LabelEntity tx(int id, String label) => LabelEntity(
      id: id,
      type: LabelType.transaction,
      reference: txId,
      label: label,
    );

    test('an export with system labels imports back, keeping only the user '
        'labels', () {
      final jsonl = codec.encode([
        tx(1, LabelSystem.autoSwap.label),
        tx(2, LabelSystem.swaps.label),
        tx(3, 'coffee'),
      ]);

      // Other wallets still see the markers in the export.
      expect(lines(jsonl).map((r) => r['label']), [
        'auto-swap',
        'swaps',
        'coffee',
      ]);
      // The importer ignores the markers instead of rejecting the file.
      final decoded = codec.decode(jsonl);
      expect(decoded.labels.map((l) => l.label), ['coffee']);
    });

    test(
      'a file made only of system labels imports nothing, without error',
      () {
        for (final system in LabelSystem.values) {
          final decoded = codec.decode(
            jsonEncode({'type': 'tx', 'ref': txId, 'label': system.label}),
          );
          expect(decoded.labels, isEmpty, reason: system.label);
        }
      },
    );

    test('a frozen output with a system label still imports its freeze', () {
      final decoded = codec.decode(
        jsonEncode({
          'type': 'output',
          'ref': ref,
          'label': LabelSystem.swaps.label,
          'spendable': false,
          'origin': bip329Origin,
        }),
      );
      expect(decoded.labels, isEmpty);
      expect(decoded.frozen, hasLength(1));
    });
  });
}
