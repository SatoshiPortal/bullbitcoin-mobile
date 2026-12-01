import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart';

import '../domain/backup_metadata_failure.dart';
import '../domain/content_sanitizer.dart';
import '../domain/entities/backup_content.dart';
import '../domain/entities/backup_inventory.dart';
import '../domain/repositories/backup_metadata_codec.dart';

const _maxRecords = 50000;
const _maxWallets = 64;
const _maxDerivations = 20000;
const _maxText = 4096;

final _privateKey = RegExp(
  r'\b[xtyuzvYUZV]prv|\b[5KLc9][1-9A-HJ-NP-Za-km-z]{50,51}\b',
);
final _confidential = RegExp(r'\bct\s*\(', caseSensitive: false);

/// Closed payload sealed by Secrets under the owning seed.
final class SeedBackupMetadataCodec implements BackupMetadataCodec {
  const SeedBackupMetadataCodec();

  static const _maxBucket = 2 * 1024 * 1024;

  static int _bucket(int length) {
    var bucket = 256;
    while (bucket < length + 4) {
      bucket *= 2;
    }
    return bucket;
  }

  @override
  Result<PreparedBackup, BackupMetadataFailure> prepare(
    BackupGroup group,
    BackupContent content,
  ) {
    if (group.isWatchOnly ||
        sanitizeContent(content).excluded != content.excluded) {
      return const Err(BackupMetadataIncompatibleFailure());
    }
    try {
      final bytes = _json(_document(group, content));
      final size = _bucket(bytes.length);
      if (size > _maxBucket) return const Err(BackupMetadataTooLargeFailure());
      final framed = Uint8List(size);
      ByteData.sublistView(framed).setUint32(0, bytes.length);
      framed.setRange(4, 4 + bytes.length, bytes);
      if (_read(group, _object(jsonDecode(utf8.decode(bytes)))) == null) {
        return const Err(BackupMetadataIncompatibleFailure());
      }
      return Ok((digest: sha256.convert(bytes).toString(), plaintext: framed));
    } on _Rejected {
      return const Err(BackupMetadataIncompatibleFailure());
    } on FormatException {
      return const Err(BackupMetadataIncompatibleFailure());
    } on ArgumentError {
      return const Err(BackupMetadataIncompatibleFailure());
    }
  }

  @override
  Result<BackupContent?, BackupMetadataFailure> decode(
    BackupGroup group,
    Uint8List plaintext,
  ) {
    try {
      if (plaintext.length < 4 || plaintext.length > _maxBucket) {
        throw const _Rejected();
      }
      final length = ByteData.sublistView(plaintext).getUint32(0);
      if (length > plaintext.length - 4 ||
          _bucket(length) != plaintext.length) {
        throw const _Rejected();
      }
      if (Uint8List.sublistView(
        plaintext,
        4 + length,
      ).any((byte) => byte != 0)) {
        throw const _Rejected();
      }
      final bytes = Uint8List.sublistView(plaintext, 4, 4 + length);
      return Ok(_read(group, _object(jsonDecode(utf8.decode(bytes)))));
    } on _Rejected {
      return const Err(BackupMetadataIncompatibleFailure());
    } on FormatException {
      return const Err(BackupMetadataIncompatibleFailure());
    }
  }

  static bool _isPublic(String descriptor) =>
      descriptor.contains('(') &&
      !_privateKey.hasMatch(descriptor) &&
      !_confidential.hasMatch(descriptor);

  // ---------------------------------------------------------------- write

  Map<String, Object?> _document(BackupGroup group, BackupContent content) {
    final wallets = [...content.wallets]
      ..sort((a, b) => a.externalDescriptor.compareTo(b.externalDescriptor));
    if (wallets.length > _maxWallets ||
        content.derivations.length > _maxDerivations ||
        content.labels.records.length > _maxRecords) {
      throw ArgumentError('backup content over the limit');
    }
    final records = [...content.labels.records]
      ..sort((a, b) {
        final byChain = a.chain.index.compareTo(b.chain.index);
        if (byChain != 0) return byChain;
        final byType = a.type.index.compareTo(b.type.index);
        return byType != 0 ? byType : a.ref.compareTo(b.ref);
      });
    final bitcoin = records.where(
      (record) => record.chain == BackupLabelChain.bitcoin,
    );
    final liquid = records.where(
      (record) => record.chain == BackupLabelChain.liquid,
    );
    final derivations = [...content.derivations]
      ..sort((a, b) => a.path.compareTo(b.path));
    final vendor = <String, Object?>{
      'v': 2,
      'kind': 'seed',
      'liquid': [for (final record in liquid) _record(record)],
      'attribution': [
        for (final record in bitcoin)
          if (record.walletId != null)
            {
              'type': record.type.name,
              'ref': record.ref,
              'wallet': record.walletId,
            },
      ],
      'wallets': [
        for (final wallet in wallets)
          {
            'id': wallet.walletId,
            'network': wallet.network.env.name,
            'script': wallet.scriptType.name,
            'external': wallet.externalDescriptor,
            'internal': wallet.internalDescriptor,
            'label': wallet.label,
            'birthday': wallet.birthday?.toUtc().toIso8601String(),
            'watch': wallet.watchOnly,
          },
      ],
      'derivations': [
        for (final derivation in derivations)
          {
            'path': derivation.path,
            'application': derivation.application,
            'status': derivation.status,
            'alias': derivation.alias,
          },
      ],
    };
    final labels = bitcoin
        .map((record) => '${jsonEncode(_bip329(record))}\n')
        .join();
    if (utf8.encode(labels).length > 1024 * 1024 ||
        _json(vendor).length > 512 * 1024) {
      throw const _Rejected();
    }
    return {'bip329': labels, 'bull': vendor};
  }

  static Map<String, Object?> _bip329(BackupLabelRecord record) => {
    'type': record.type.name,
    'ref': record.ref,
    'label': ?record.label,
    'origin': ?record.origin,
    'spendable': ?record.spendable,
  };

  static Map<String, Object?> _record(BackupLabelRecord record) => {
    'type': record.type.name,
    'ref': record.ref,
    'label': ?record.label,
    'origin': ?record.origin,
    'spendable': ?record.spendable,
    'wallet': ?record.walletId,
  };

  static Uint8List _json(Object value) =>
      Uint8List.fromList(utf8.encode(jsonEncode(value)));

  BackupContent? _read(BackupGroup group, Map<String, Object?> payload) {
    _only(
      payload,
      const {'bip329', 'bull'},
      required: const {'bip329', 'bull'},
    );
    final labels = payload['bip329'];
    if (labels is! String || utf8.encode(labels).length > 1024 * 1024) {
      throw const _Rejected();
    }
    final vendor = _object(payload['bull']);
    if (_json(vendor).length > 512 * 1024) throw const _Rejected();
    final document = _only(
      vendor,
      const {'v', 'kind', 'liquid', 'attribution', 'wallets', 'derivations'},
      required: const {
        'v',
        'kind',
        'liquid',
        'attribution',
        'wallets',
        'derivations',
      },
    );
    if (document['v'] != 2) throw const _Rejected();
    if (document['kind'] != 'seed' || group.isWatchOnly) return null;
    final walletsJson = _list(document['wallets']);
    if (walletsJson.isEmpty || walletsJson.length > _maxWallets) {
      throw const _Rejected();
    }
    final wallets = <BackupWallet>[];
    for (final entry in walletsJson) {
      final data = _only(
        _object(entry),
        const {
          'id',
          'network',
          'script',
          'external',
          'internal',
          'label',
          'birthday',
          'watch',
        },
        required: const {
          'id',
          'network',
          'script',
          'external',
          'internal',
          'label',
          'birthday',
          'watch',
        },
      );
      final scriptType = ScriptType.values
          .where((value) => value.name == data['script'])
          .firstOrNull;
      final env = NetworkEnv.values
          .where((value) => value.name == data['network'])
          .firstOrNull;
      final external = _requiredText(data['external']);
      final internal = _requiredText(data['internal']);
      final birthday = _text(data['birthday']);
      final watch = data['watch'];
      if (env != group.network.env) return null;
      if (scriptType == null ||
          watch != false ||
          !_isPublic(external) ||
          !_isPublic(internal)) {
        throw const _Rejected();
      }
      wallets.add(
        BackupWallet(
          walletId: _requiredText(data['id']),
          network: group.network,
          scriptType: scriptType,
          externalDescriptor: external,
          internalDescriptor: internal,
          label: _text(data['label']),
          birthday: birthday == null ? null : DateTime.parse(birthday),
          watchOnly: false,
        ),
      );
    }
    (String, String) pair(BackupWallet wallet) => (
      canonicalDescriptor(wallet.externalDescriptor),
      canonicalDescriptor(wallet.internalDescriptor),
    );
    final archived = wallets.map(pair).toSet();
    final local = group.wallets.map(pair).toSet();
    if (archived.length != wallets.length ||
        local.length != group.wallets.length ||
        local.length != archived.length ||
        !local.containsAll(archived) ||
        wallets.map((wallet) => wallet.walletId).toSet().length !=
            wallets.length) {
      return null;
    }

    final attribution = <(BackupLabelType, String), String>{};
    for (final entry in _list(document['attribution'])) {
      final data = _only(
        _object(entry),
        const {'type', 'ref', 'wallet'},
        required: const {'type', 'ref', 'wallet'},
      );
      final type = _type(data['type']);
      attribution[(type, _requiredText(data['ref']))] = _requiredText(
        data['wallet'],
      );
    }
    final records = <BackupLabelRecord>[];
    // No BIP329 item means no Bitcoin label.
    final lines = labels.split('\n');
    for (final line in lines) {
      if (line.isEmpty) continue;
      final data = _only(
        _object(jsonDecode(line)),
        const {'type', 'ref', 'label', 'origin', 'spendable'},
        required: const {'type', 'ref'},
      );
      final type = _type(data['type']);
      final ref = _requiredText(data['ref']);
      final spendable = data['spendable'];
      if (spendable != null && spendable is! bool) throw const _Rejected();
      records.add(
        BackupLabelRecord(
          chain: BackupLabelChain.bitcoin,
          type: type,
          ref: ref,
          label: _text(data['label']),
          origin: _text(data['origin']),
          spendable: spendable as bool?,
          walletId: attribution[(type, ref)],
        ),
      );
    }
    for (final entry in _list(document['liquid'])) {
      final data = _only(
        _object(entry),
        const {'type', 'ref', 'label', 'origin', 'spendable', 'wallet'},
        required: const {'type', 'ref'},
      );
      final spendable = data['spendable'];
      if (spendable != null && spendable is! bool) throw const _Rejected();
      records.add(
        BackupLabelRecord(
          chain: BackupLabelChain.liquid,
          type: _type(data['type']),
          ref: _requiredText(data['ref']),
          label: _text(data['label']),
          origin: _text(data['origin']),
          spendable: spendable as bool?,
          walletId: _text(data['wallet']),
        ),
      );
    }
    if (records.length > _maxRecords) throw const _Rejected();
    final derivationsJson = _list(document['derivations']);
    if (derivationsJson.length > _maxDerivations) throw const _Rejected();
    final derivations = [
      for (final entry in derivationsJson)
        _derivation(
          _only(
            _object(entry),
            const {'path', 'application', 'status', 'alias'},
            required: const {'path', 'application', 'status', 'alias'},
          ),
        ),
    ];
    return BackupContent(
      labels: LabelsSnapshot(
        records: records,
        unattributedCount: 0,
        skippedCount: 0,
      ),
      wallets: wallets,
      derivations: derivations,
    );
  }

  static BackupDerivation _derivation(Map<String, Object?> data) =>
      BackupDerivation(
        path: _requiredText(data['path']),
        application: _requiredText(data['application']),
        status: _requiredText(data['status']),
        alias: _text(data['alias']),
      );

  /// A closed object: nothing but the listed keys, and every required one.
  static Map<String, Object?> _only(
    Map<String, Object?> data,
    Set<String> allowed, {
    required Set<String> required,
  }) {
    if (!allowed.containsAll(data.keys) ||
        !data.keys.toSet().containsAll(required)) {
      throw const _Rejected();
    }
    return data;
  }

  static BackupLabelType _type(Object? value) =>
      BackupLabelType.values.where((type) => type.name == value).firstOrNull ??
      (throw const _Rejected());

  static Map<String, Object?> _object(Object? value) =>
      value is Map ? value.cast<String, Object?>() : throw const _Rejected();

  static List<Object?> _list(Object? value) =>
      value is List ? value.cast<Object?>() : throw const _Rejected();

  static String _requiredText(Object? value) =>
      _text(value, required: true) ?? (throw const _Rejected());

  static String? _text(Object? value, {bool required = false}) {
    if (value == null) return required ? throw const _Rejected() : null;
    if (value is! String || value.length > _maxText) {
      throw const _Rejected();
    }
    if (required && value.isEmpty) throw const _Rejected();
    return value;
  }
}

final class _Rejected implements Exception {
  const _Rejected();
}
