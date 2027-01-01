import 'dart:convert';

import 'package:ark/ark.dart';
import 'package:crypto/crypto.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/ark_failure.dart';
import '../domain/ark_lightning_wallet.dart';

final class SharedPreferencesArkLightningWalletRepository
    implements ArkLightningWalletRepository {
  late final _preferences = SharedPreferencesAsync();

  String _key(ArkAccountId account) =>
      'ark.lightning.wallet.${sha256.convert(utf8.encode(account.canonical))}';

  @override
  Future<Result<ArkLightningWallet?, ArkFailure>> read(
    ArkAccountId account,
  ) async {
    try {
      final stored = await _preferences.getString(_key(account));
      return Ok(ArkLightningWallet.values.asNameMap()[stored]);
    } on Exception catch (_) {
      return const Err(ArkFeatureStorageFailure());
    }
  }

  @override
  Future<Result<void, ArkFailure>> save(
    ArkAccountId account,
    ArkLightningWallet wallet,
  ) async {
    try {
      await _preferences.setString(_key(account), wallet.name);
      return const Ok(null);
    } on Exception catch (_) {
      return const Err(ArkFeatureStorageFailure());
    }
  }
}
