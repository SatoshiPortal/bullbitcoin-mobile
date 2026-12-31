import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:bull_logger/bull_logger.dart';
import 'package:crypto/crypto.dart';
import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart';

import '../domain/backup_metadata_failure.dart';
import '../domain/content_sanitizer.dart';
import '../domain/entities/backup_content.dart';
import '../domain/entities/backup_inventory.dart';
import '../domain/repositories/backup_metadata_codec.dart';

const _maxRecords = 50000;
const _maxLabelBytes = 1024 * 1024;
const _maxWallets = 64;
const _maxDerivations = 20000;
const _maxText = 4096;
const _maxBucket = 2 * 1024 * 1024;

final _privateKey = RegExp(
  r'\b[xtyuzvYUZV]prv|\b[5KLc9][1-9A-HJ-NP-Za-km-z]{50,51}\b',
);
final _confidential = RegExp(r'\bct\s*\(', caseSensitive: false);

/// A descriptor key origin: the seed fingerprint, then the derivation path.
final _keyOrigin = RegExp(r'^\[[0-9a-f]{8}(/[0-9]{1,10}h?){1,10}\]$');

int _bucket(int length) {
  var bucket = 256;
  while (bucket < length + 4) {
    bucket *= 2;
  }
  return bucket;
}

/// Closed payload sealed by Secrets under the owning seed.
///
/// Prepare runs in a fresh isolate, so the message carries the group and the
/// sanitized content only: never key material, a storage handle or a stream.
final class SeedBackupMetadataCodec implements BackupMetadataCodec {
  const SeedBackupMetadataCodec();

  @override
  Future<Result<PreparedBackup, BackupMetadataFailure>> prepare(
    BackupGroup group,
    BackupContent content,
  ) async {
    try {
      // Only the two arguments and a top-level function cross the boundary:
      // the closure captures nothing else, in particular not `this`.
      return await Isolate.run(() => prepareSeedBackupMetadata(group, content));
    } on RemoteError {
      return _offloadFailed();
    } on IsolateSpawnException {
      return _offloadFailed();
    } on ArgumentError {
      // A message the isolate cannot take is refused before it starts.
      return _offloadFailed();
    }
  }

  /// A failed spawn or transfer wrote nothing and kept nothing: the next run
  /// tries again. The label is fixed, so no content ever reaches the log.
  static Result<PreparedBackup, BackupMetadataFailure> _offloadFailed() {
    log.warning('backup_metadata.codec.prepare.offload.failed');
    return const Err(BackupMetadataUnexpectedFailure());
  }

  @override
  Result<BackupContent?, BackupMetadataFailure> decode(
    BackupGroup group,
    Uint8List plaintext, {
    bool allowUnmatchedAccounts = false,
  }) {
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
      return Ok(
        _read(
          group,
          _object(jsonDecode(utf8.decode(bytes))),
          allowUnmatchedAccounts: allowUnmatchedAccounts,
        ),
      );
    } on _Rejected {
      return const Err(BackupMetadataIncompatibleFailure());
    } on FormatException {
      return const Err(BackupMetadataIncompatibleFailure());
    } on ArgumentError {
      return const Err(BackupMetadataIncompatibleFailure());
    }
  }

  static bool _isPublic(String descriptor) =>
      descriptor.contains('(') &&
      !_privateKey.hasMatch(descriptor) &&
      !_confidential.hasMatch(descriptor);

  // ---------------------------------------------------------------- write

  static Map<String, Object?> _document(
    BackupGroup group,
    BackupContent content,
  ) {
    final silent = content.silentAccount;
    if (silent != null &&
        !_silentNetworkMatches(group.network, silent.address)) {
      throw const _Rejected();
    }
    for (final record in content.labels.records) {
      if (record.chain == BackupLabelChain.liquid &&
          record.walletId != null &&
          (!group.liquidWalletIds.contains(record.walletId) ||
              content.wallets.any(
                (wallet) => wallet.walletId == record.walletId,
              ))) {
        throw const _Rejected();
      }
    }
    final legacy = _legacyDocument(group, content);
    if (content.wallets.isEmpty) {
      if (content.silentAccount != null) throw const _Rejected();
      if (content.labels.records.any(
        (record) => record.chain == BackupLabelChain.bitcoin,
      )) {
        throw const _Rejected();
      }
      return legacy;
    }
    final oldVendor = _object(legacy['bull']);
    final wallets = _list(oldVendor['wallets']).map(_object);
    final accountLabels = <String, List<Map<String, Object?>>>{};
    final accounts = <Map<String, Object?>>[];
    for (final wallet in wallets) {
      final id = _requiredText(wallet['id']);
      final labels = <Map<String, Object?>>[];
      accountLabels[id] = labels;
      accounts.add({
        'type': 'multi_bip380',
        'descriptor': [wallet['external'], wallet['internal']],
        'name': ?_text(wallet['label']),
        'labels': labels,
        'proprietary': {
          'bull': {
            'id': id,
            'script': wallet['script'],
            'birthday': wallet['birthday'],
          },
        },
      });
    }
    final unattributed = <Map<String, Object?>>[];
    final records = [
      for (final record in content.labels.records)
        if (record.chain == BackupLabelChain.bitcoin)
          (record: record, sortKey: jsonEncode(_record(record))),
    ]..sort((a, b) => a.sortKey.compareTo(b.sortKey));
    for (final entry in records) {
      final record = entry.record;
      final labels = record.walletId == null
          ? unattributed
          : accountLabels[record.walletId];
      if (labels == null) throw const _Rejected();
      labels.add(_bip329(record));
    }
    return {
      'version': 'BIP139-1',
      'network': _network(group.network),
      'accounts': accounts,
      'proprietary': {
        'bull': {
          'v': content.silentAccount == null ? 3 : 5,
          'kind': 'seed',
          'liquid': oldVendor['liquid'],
          'derivations': oldVendor['derivations'],
          if (content.silentAccount case final account?)
            'silent': _silent(account),
          if (unattributed.isNotEmpty) 'unattributed': unattributed,
        },
      },
    };
  }

  static String _network(BitcoinNetwork network) => switch (network) {
    BitcoinNetwork.mainnet => 'bitcoin',
    BitcoinNetwork.testnet => 'testnet3',
    BitcoinNetwork.signet => 'signet',
    BitcoinNetwork.regtest => 'regtest',
  };

  static Map<String, Object?> _legacyDocument(
    BackupGroup group,
    BackupContent content,
  ) {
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
        if (byType != 0) return byType;
        final byRef = a.ref.compareTo(b.ref);
        if (byRef != 0 || a.chain != BackupLabelChain.liquid) return byRef;
        // Two Liquid records can name the same item with different text or
        // wallet. The serialized record then decides their order, so the
        // plaintext and its digest never depend on the order handed in.
        return jsonEncode(_record(a)).compareTo(jsonEncode(_record(b)));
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
    if (utf8.encode(labels).length > _maxLabelBytes ||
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

  static final _silentAddress = RegExp(
    r'^(sp1|tsp1|sprt1)[023456789acdefghjklmnpqrstuvwxyz]{20,200}$',
  );

  static bool _isHeight(Object? value) =>
      value is int && value >= 0 && value <= 0xffffffff;

  /// Always the current record: an account without its path is not written.
  static Map<String, Object?> _silent(BackupSilentAccount account) {
    final origin = account.origin;
    final birthday = account.birthdayHeight;
    if (!_silentAddress.hasMatch(account.address) ||
        origin == null ||
        !_keyOrigin.hasMatch(origin) ||
        (birthday != null && !_isHeight(birthday))) {
      throw const _Rejected();
    }
    return {
      'address': account.address,
      'origin': origin,
      'birthday_height': ?birthday,
    };
  }

  static BackupSilentAccount? _readSilent(Object? value) {
    if (value == null) return null;
    final data = _object(value);
    if (data.containsKey('scan_floor')) {
      // The version 4 record. Its floor was the same protocol constant in
      // every backup and was never used to restore: only the address is kept.
      _only(
        data,
        const {'address', 'scan_floor'},
        required: const {'address', 'scan_floor'},
      );
      final address = _requiredText(data['address']);
      if (!_silentAddress.hasMatch(address) || !_isHeight(data['scan_floor'])) {
        throw const _Rejected();
      }
      return BackupSilentAccount(address: address);
    }
    _only(
      data,
      const {'address', 'origin', 'birthday_height'},
      required: const {'address', 'origin'},
    );
    final birthday = data['birthday_height'];
    if (birthday != null && birthday is! int) throw const _Rejected();
    final result = BackupSilentAccount(
      address: _requiredText(data['address']),
      origin: _requiredText(data['origin']),
      birthdayHeight: birthday as int?,
    );
    _silent(result);
    return result;
  }

  static bool _silentNetworkMatches(BitcoinNetwork network, String address) =>
      address.startsWith(switch (network) {
        BitcoinNetwork.mainnet => 'sp1',
        BitcoinNetwork.testnet || BitcoinNetwork.signet => 'tsp1',
        BitcoinNetwork.regtest => 'sprt1',
      });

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

  static BackupContent? _read(
    BackupGroup group,
    Map<String, Object?> payload, {
    bool allowUnmatchedAccounts = false,
  }) {
    if (payload.containsKey('version')) {
      return _readBip139(group, payload, allowUnmatchedAccounts);
    }
    if (_object(payload['bull']).containsKey('silent')) throw const _Rejected();
    return _readLegacy(
      group,
      payload,
      allowUnmatchedAccounts: allowUnmatchedAccounts,
    );
  }

  static BackupContent? _readBip139(
    BackupGroup group,
    Map<String, Object?> payload,
    bool allowUnmatchedAccounts,
  ) {
    _only(
      payload,
      const {'version', 'network', 'accounts', 'proprietary'},
      required: const {'version', 'network', 'accounts', 'proprietary'},
    );
    if (payload['version'] != 'BIP139-1') throw const _Rejected();
    if (payload['network'] != _network(group.network)) return null;
    final proprietary = _only(
      _object(payload['proprietary']),
      const {'bull'},
      required: const {'bull'},
    );
    final vendor = _only(
      _object(proprietary['bull']),
      const {'v', 'kind', 'liquid', 'derivations', 'unattributed', 'silent'},
      required: const {'v', 'kind', 'liquid', 'derivations'},
    );
    // 3: no Silent Payments account. 4, read only: its address and a scan
    // floor. 5: its address, its derivation path and, when recorded, its
    // birthday height.
    final version = vendor['v'];
    if (version != 3 && version != 4 && version != 5) throw const _Rejected();
    if ((version != 3) != vendor.containsKey('silent')) throw const _Rejected();
    if (version != 3 &&
        (version == 4) != _object(vendor['silent']).containsKey('scan_floor')) {
      throw const _Rejected();
    }
    if (vendor['kind'] != 'seed' || group.isWatchOnly) return null;
    final accounts = _list(payload['accounts']);
    if (accounts.isEmpty || accounts.length > _maxWallets) {
      throw const _Rejected();
    }
    final wallets = <Object?>[];
    final records = <BackupLabelRecord>[];
    var labelBytes = 0;
    void addRecord(Object? entry, String? owner) {
      final data = _only(
        _object(entry),
        const {'type', 'ref', 'label', 'origin', 'spendable'},
        required: const {'type', 'ref'},
      );
      labelBytes += _json(data).length + 1;
      if (records.length >= _maxRecords || labelBytes > _maxLabelBytes) {
        throw const _Rejected();
      }
      final spendable = data['spendable'];
      if (spendable != null && spendable is! bool) throw const _Rejected();
      records.add(
        BackupLabelRecord(
          chain: BackupLabelChain.bitcoin,
          type: _type(data['type']),
          ref: _requiredText(data['ref']),
          label: _text(data['label']),
          origin: _text(data['origin']),
          spendable: spendable as bool?,
          walletId: owner,
        ),
      );
    }

    for (final entry in accounts) {
      final account = _only(
        _object(entry),
        const {'type', 'descriptor', 'name', 'labels', 'proprietary'},
        required: const {'type', 'descriptor', 'labels', 'proprietary'},
      );
      final descriptors = _list(account['descriptor']);
      if (account['type'] != 'multi_bip380' || descriptors.length != 2) {
        throw const _Rejected();
      }
      final accountProprietary = _only(
        _object(account['proprietary']),
        const {'bull'},
        required: const {'bull'},
      );
      final bull = _only(
        _object(accountProprietary['bull']),
        const {'id', 'script', 'birthday'},
        required: const {'id', 'script', 'birthday'},
      );
      final id = _requiredText(bull['id']);
      wallets.add({
        'id': id,
        'network': group.network.env.name,
        'script': bull['script'],
        'external': descriptors[0],
        'internal': descriptors[1],
        'label': account['name'],
        'birthday': bull['birthday'],
        'watch': false,
      });
      for (final label in _list(account['labels'])) {
        addRecord(label, id);
      }
    }
    for (final label in _list(vendor['unattributed'] ?? const [])) {
      addRecord(label, null);
    }
    final liquid = _list(vendor['liquid']);
    for (final entry in liquid) {
      final id = _text(_object(entry)['wallet']);
      if (id != null &&
          ((!allowUnmatchedAccounts && !group.liquidWalletIds.contains(id)) ||
              wallets.any((wallet) => _object(wallet)['id'] == id))) {
        throw const _Rejected();
      }
    }
    return _readLegacy(
      group,
      {
        'bip329': '',
        'bull': {
          'v': 2,
          'kind': 'seed',
          'wallets': wallets,
          'attribution': <Object?>[],
          'liquid': liquid,
          'derivations': vendor['derivations'],
          if (vendor.containsKey('silent')) 'silent': vendor['silent'],
        },
      },
      bitcoinRecords: records,
      allowUnmatchedAccounts: allowUnmatchedAccounts,
    );
  }

  static BackupContent? _readLegacy(
    BackupGroup group,
    Map<String, Object?> payload, {
    List<BackupLabelRecord> bitcoinRecords = const [],
    bool allowUnmatchedAccounts = false,
  }) {
    _only(
      payload,
      const {'bip329', 'bull'},
      required: const {'bip329', 'bull'},
    );
    final labels = payload['bip329'];
    if (labels is! String || utf8.encode(labels).length > _maxLabelBytes) {
      throw const _Rejected();
    }
    final vendor = _object(payload['bull']);
    if (_json(vendor).length > 512 * 1024) throw const _Rejected();
    final document = _only(
      vendor,
      const {
        'v',
        'kind',
        'liquid',
        'attribution',
        'wallets',
        'derivations',
        'silent',
      },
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
    if (walletsJson.length > _maxWallets) {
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
        (!allowUnmatchedAccounts &&
            (local.length != archived.length ||
                !local.containsAll(archived))) ||
        wallets.map((wallet) => wallet.walletId).toSet().length !=
            wallets.length) {
      if (allowUnmatchedAccounts) throw const _Rejected();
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
    final records = <BackupLabelRecord>[...bitcoinRecords];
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
    final silent = _readSilent(document['silent']);
    if (silent != null &&
        !_silentNetworkMatches(group.network, silent.address)) {
      throw const _Rejected();
    }
    return BackupContent(
      labels: LabelsSnapshot(
        records: records,
        unattributedCount: 0,
        skippedCount: 0,
      ),
      wallets: wallets,
      derivations: derivations,
      silentAccount: silent,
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

/// Everything one preparation decides, as a pure function of the group and its
/// sanitized content: no seed, key, storage handle or stream is read or kept,
/// so it is safe to run in another isolate, whose message is those two
/// arguments alone.
Result<PreparedBackup, BackupMetadataFailure> prepareSeedBackupMetadata(
  BackupGroup group,
  BackupContent content,
) {
  if (group.isWatchOnly ||
      sanitizeContent(content).excluded != content.excluded) {
    return const Err(BackupMetadataIncompatibleFailure());
  }
  try {
    final document = SeedBackupMetadataCodec._document(group, content);
    final bytes = SeedBackupMetadataCodec._json(document);
    final size = _bucket(bytes.length);
    if (size > _maxBucket) return const Err(BackupMetadataTooLargeFailure());
    final framed = Uint8List(size);
    ByteData.sublistView(framed).setUint32(0, bytes.length);
    framed.setRange(4, 4 + bytes.length, bytes);
    if (SeedBackupMetadataCodec._read(group, document) == null) {
      return const Err(BackupMetadataIncompatibleFailure());
    }
    // A metadata upload creates its own reservation. Including those active
    // paths in change detection would make two networks sharing a seed
    // trigger uploads for each other. The encrypted bytes retain every path.
    final vendor = document.containsKey('proprietary')
        ? SeedBackupMetadataCodec._object(
            SeedBackupMetadataCodec._object(document['proprietary'])['bull'],
          )
        : SeedBackupMetadataCodec._object(document['bull']);
    final derivations = SeedBackupMetadataCodec._list(vendor['derivations']);
    final changes = derivations.where((entry) {
      final row = SeedBackupMetadataCodec._object(entry);
      return row['application'] != 'backup_data' ||
          row['status'] != 'active' ||
          row['alias'] != null;
    }).toList();
    var digestBytes = bytes;
    if (changes.length != derivations.length) {
      vendor['derivations'] = changes;
      digestBytes = SeedBackupMetadataCodec._json(document);
    }
    return Ok((
      digest: sha256.convert(digestBytes).toString(),
      plaintext: framed,
    ));
  } on _Rejected {
    return const Err(BackupMetadataIncompatibleFailure());
  } on FormatException {
    return const Err(BackupMetadataIncompatibleFailure());
  } on ArgumentError {
    return const Err(BackupMetadataIncompatibleFailure());
  }
}

final class _Rejected implements Exception {
  const _Rejected();
}
