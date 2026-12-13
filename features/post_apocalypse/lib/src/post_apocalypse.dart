import 'package:flutter/foundation.dart';
import 'package:hashcover/hashcover.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';

import 'data/post_apocalypse_storage.dart';
import 'domain/post_apocalypse_failure.dart';

/// Public Post-Apocalypse facade registered in the app service locator.
abstract interface class PostApocalypse {
  ValueListenable<bool> get activated;
  Future<Result<void, PostApocalypseFailure>> activate();
  Future<Result<HashcoverWallet, PostApocalypseFailure>> wallet();
}

/// Default [PostApocalypse] capability backed by `packages/secrets`.
final class PostApocalypseCapability implements PostApocalypse {
  final ActiveEnvironmentReader _env;
  final WalletInventory _inv;
  final HashcoverWalletRepository _wallets;
  final PostApocalypsePreferencesRepository _prefs;
  final ValueNotifier<bool> _activated = ValueNotifier<bool>(false);

  PostApocalypseCapability({
    required this._env,
    required this._inv,
    required this._wallets,
    required this._prefs,
  });

  @override
  ValueListenable<bool> get activated => _activated;

  Future<PostApocalypseFailure?> _gate() async =>
      switch (await _env.readActiveEnvironment()) {
        Err() => const PostApocalypsePreferencesFailure(),
        Ok(:final value) when value.bitcoinNetwork == BitcoinNetwork.regtest =>
          null,
        Ok() => const PostApocalypseUnsupportedNetwork(),
      };

  Future<bool> refresh() async {
    final active =
        await _gate() == null &&
        switch (await _prefs.readFingerprint(BitcoinNetwork.regtest)) {
          Ok(:final value) => value != null,
          Err() => false,
        };
    return _activated.value = active;
  }

  Future<Result<HashcoverWallet, PostApocalypseFailure>> _open(
    Fingerprint fp,
  ) => _wallets.open(BitcoinNetwork.regtest, HashcoverNetwork.regtest, fp);

  @override
  Future<Result<void, PostApocalypseFailure>> activate() async {
    if (await _gate() case final err?) return Err(err);
    const net = BitcoinNetwork.regtest;
    final sel = await _inv.walletsForNetwork(net);
    if (sel case Err(:final failure)) {
      return Err(PostApocalypseSecretFailure(failure));
    }
    final s = (sel as Ok<WalletSelection, SecretFailure>).value;
    final w = s.defaultWallet;
    final fp = w == null || !s.isComplete
        ? null
        : (w.secretFingerprint ?? w.masterFingerprint);
    if (fp == null) return const Err(PostApocalypseNoDefaultWallet());
    if (await _open(fp) case Err(:final failure)) return Err(failure);
    final saved = await _prefs.saveFingerprint(net, fp);
    if (saved is Ok<void, PostApocalypseFailure>) _activated.value = true;
    return saved;
  }

  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> wallet() async {
    if (await _gate() case final err?) return Err(err);
    switch (await _prefs.readFingerprint(BitcoinNetwork.regtest)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: null):
        return const Err(PostApocalypseNoDefaultWallet());
      case Ok(value: final fp?):
        return _open(fp);
    }
  }

  @internal
  void dispose() {
    _wallets.dispose();
    _activated.dispose();
  }
}
