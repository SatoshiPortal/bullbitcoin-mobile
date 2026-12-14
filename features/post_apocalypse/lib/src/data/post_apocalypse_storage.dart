import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:backup_metadata/backup_metadata.dart';
import 'package:hashcover/hashcover.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/post_apocalypse_failure.dart';

/// Maps supported Bitcoin networks to their [HashcoverNetwork].
HashcoverNetwork? hashcoverNetworkFor(BitcoinNetwork network) =>
    switch (network) {
      BitcoinNetwork.testnet => HashcoverNetwork.shrincsnet,
      BitcoinNetwork.regtest => HashcoverNetwork.regtest,
      BitcoinNetwork.mainnet || BitcoinNetwork.signet => null,
    };

/// Persists activated wallet fingerprints and backup counter state per network.
final class PostApocalypsePreferencesRepository {
  SharedPreferencesAsync? _prefs;
  PostApocalypsePreferencesRepository([this._prefs]);
  SharedPreferencesAsync get _store => _prefs ??= SharedPreferencesAsync();
  static const _holderKey = 'post_apocalypse.holder';
  static final _hex96 = RegExp(r'^[0-9a-f]{96}$');
  static final _hex32 = RegExp(r'^[0-9a-f]{32}$');
  static String _key(BitcoinNetwork n) =>
      'post_apocalypse.activated_fingerprint.${n.name}';
  static String _backupKey(BitcoinNetwork n) =>
      'post_apocalypse.backup_state.${n.name}';
  static String _claimedKey(BitcoinNetwork n) =>
      'post_apocalypse.claimed.${n.name}';
  static String _otherPhoneSignedKey(BitcoinNetwork n) =>
      'post_apocalypse.other_phone_signed.${n.name}';

  Future<Result<Fingerprint?, PostApocalypseFailure>> readFingerprint(
    BitcoinNetwork n,
  ) async {
    try {
      final raw = await _store.getString(_key(n));
      return Ok(raw == null || raw.isEmpty ? null : Fingerprint(raw));
    } on Exception catch (_) {
      return const Err(PostApocalypsePreferencesFailure());
    }
  }

  Future<Result<void, PostApocalypseFailure>> saveFingerprint(
    BitcoinNetwork n,
    Fingerprint fp,
  ) async {
    try {
      await _store.setString(_key(n), fp.hex);
      return const Ok(null);
    } on Exception catch (_) {
      return const Err(PostApocalypsePreferencesFailure());
    }
  }

  Future<String> readOrCreateHolderId([Random? random]) async {
    final existing = await _store.getString(_holderKey);
    if (existing != null && _hex32.hasMatch(existing)) {
      return existing;
    }
    final rng = random ?? Random.secure();
    final created = List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _store.setString(_holderKey, created);
    return created;
  }

  Future<BackupHashcoverState?> readBackupState(BitcoinNetwork n) async {
    final raw = await _store.getString(_backupKey(n));
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Invalid stored backup state');
    }
    final key = decoded['key'];
    final next = decoded['next_counter'];
    final holder = decoded['holder'];
    if (key is! String ||
        !_hex96.hasMatch(key) ||
        next is! int ||
        next < 0 ||
        next > 65536 ||
        holder is! String ||
        !_hex32.hasMatch(holder)) {
      throw const FormatException('Invalid stored backup state');
    }
    return BackupHashcoverState(key: key, nextCounter: next, holder: holder);
  }

  Future<void> saveBackupState(BitcoinNetwork n, BackupHashcoverState s) =>
      _store.setString(
        _backupKey(n),
        jsonEncode({
          'key': s.key,
          'next_counter': s.nextCounter,
          'holder': s.holder,
        }),
      );

  Future<String?> readClaimedKey(BitcoinNetwork n) async {
    final raw = await _store.getString(_claimedKey(n));
    return raw == null || raw.isEmpty ? null : raw;
  }

  Future<void> saveClaimedKey(BitcoinNetwork n, String key) =>
      _store.setString(_claimedKey(n), key);

  Future<bool> readOtherPhoneSigned(BitcoinNetwork n, String key) async {
    final raw = await _store.getString(_otherPhoneSignedKey(n));
    return raw != null && raw.isNotEmpty && raw == key;
  }

  Future<void> saveOtherPhoneSigned(BitcoinNetwork n, String key) =>
      _store.setString(_otherPhoneSignedKey(n), key);
}

typedef DirFn = Future<Directory> Function();
typedef OpenFn = Future<Result<HashcoverWallet, SecretFailure>> Function(
  Secret,
  HashcoverNetwork,
  String,
  String,
);

/// Opens and caches [HashcoverWallet] handles keyed by `(network, fingerprint)`.
final class HashcoverWalletRepository {
  final Secrets _secrets;
  final DirFn _supportDir;
  final OpenFn _opener;
  ({
    BitcoinNetwork net,
    HashcoverNetwork hc,
    Fingerprint fp,
    HashcoverWallet w,
  })?
  _cached;
  Future<void> _openLock = Future<void>.value();

  HashcoverWalletRepository({
    required this._secrets,
    @visibleForTesting DirFn? supportDir,
    @visibleForTesting OpenFn? opener,
  }) : _supportDir = supportDir ?? getApplicationSupportDirectory,
       _opener =
           opener ??
           ((s, n, d, st) =>
               s.hashcover.wallet(network: n, dataDir: d, stateDir: st));

  HashcoverWallet? opened(BitcoinNetwork btc) {
    final c = _cached;
    return c != null && c.net == btc && c.hc == hashcoverNetworkFor(btc)
        ? c.w
        : null;
  }

  Future<Result<HashcoverWallet, PostApocalypseFailure>> open(
    BitcoinNetwork btc,
    HashcoverNetwork hc,
    Fingerprint fp,
  ) {
    final run = _openLock.then((_) => _openLocked(btc, hc, fp));
    _openLock = run.then((_) {}, onError: (_, _) {});
    return run;
  }

  Future<Result<HashcoverWallet, PostApocalypseFailure>> _openLocked(
    BitcoinNetwork btc,
    HashcoverNetwork hc,
    Fingerprint fp,
  ) async {
    final c = _cached;
    if (c != null && c.net == btc && c.hc == hc && c.fp == fp) {
      return Ok(c.w);
    }
    final String data;
    final String state;
    try {
      final root = p.join((await _supportDir()).path, 'post_apocalypse');
      data = p.join(root, 'data');
      state = p.join(root, 'state');
      await Directory(data).create(recursive: true);
      await Directory(state).create(recursive: true);
    } on Exception catch (_) {
      return const Err(PostApocalypseStorageFailure());
    }
    switch (await _secrets.fetch(fp)) {
      case Err(:final failure):
        return Err(PostApocalypseSecretFailure(failure));
      case Ok(value: final sec):
        switch (await _opener(sec, hc, data, state)) {
          case Err(:final failure):
            return Err(PostApocalypseSecretFailure(failure));
          case Ok(value: final w):
            final prev = _cached;
            if (prev != null && !identical(prev.w, w)) {
              prev.w.dispose();
            }
            _cached = (net: btc, hc: hc, fp: fp, w: w);
            return Ok(w);
        }
    }
  }

  void dispose() {
    _cached?.w.dispose();
    _cached = null;
  }
}
