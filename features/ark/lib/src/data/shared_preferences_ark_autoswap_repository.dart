import 'dart:convert';

import 'package:ark/ark.dart';
import 'package:crypto/crypto.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/ark_autoswap_settings.dart';
import '../domain/ark_failure.dart';
import '../domain/repositories/ark_autoswap_repository.dart';

/// Kept per Ark account. A record that cannot be read is a failure, never the default: the user may have turned the transfers off.
final class SharedPreferencesArkAutoswapRepository
    implements ArkAutoswapRepository {
  final SharedPreferencesAsync _preferences;
  SharedPreferencesArkAutoswapRepository()
    : _preferences = SharedPreferencesAsync();

  String _key(String name, ArkAccountId account) =>
      'ark.autoswap.$name.${sha256.convert(utf8.encode(account.canonical))}';

  Future<Result<T?, ArkFailure>> _read<T extends Object>(
    String key,
    T Function(Map<String, Object?> json) decode,
  ) async {
    try {
      final stored = await _preferences.getString(key);
      return Ok(
        stored == null
            ? null
            : decode(jsonDecode(stored) as Map<String, Object?>),
      );
    } on Exception catch (_) {
      return const Err(ArkFeatureStorageFailure());
    } on TypeError catch (_) {
      return const Err(ArkFeatureStorageFailure());
    }
  }

  Future<Result<void, ArkFailure>> _write(
    String key,
    Map<String, Object?>? json,
  ) async {
    try {
      json == null
          ? await _preferences.remove(key)
          : await _preferences.setString(key, jsonEncode(json));
      return const Ok(null);
    } on Exception catch (_) {
      return const Err(ArkFeatureStorageFailure());
    }
  }

  @override
  Future<Result<ArkAutoswapSettings, ArkFailure>> settings(
    ArkAccountId account,
  ) async {
    final stored = await _read(
      _key('settings', account),
      (json) => ArkAutoswapSettings(
        enabled: json['enabled'] as bool,
        triggerSats: json['trigger'] as int,
        targetSats: json['target'] as int,
        maxFeePercent: (json['maxFee'] as num).toDouble(),
        recipientWalletId: json['wallet'] as String?,
      ),
    );
    return switch (stored) {
      Ok(:final value) => Ok(value ?? const ArkAutoswapSettings()),
      Err(:final failure) => Err(failure),
    };
  }

  @override
  Future<Result<void, ArkFailure>> saveSettings(
    ArkAccountId account,
    ArkAutoswapSettings settings,
  ) => _write(_key('settings', account), {
    'enabled': settings.enabled,
    'trigger': settings.triggerSats,
    'target': settings.targetSats,
    'maxFee': settings.maxFeePercent,
    'wallet': settings.recipientWalletId,
  });

  @override
  Future<Result<ArkAutoswapTransfer?, ArkFailure>> transfer(
    ArkAccountId account,
  ) => _read(
    _key('transfer', account),
    (json) => ArkAutoswapTransfer(
      walletId: json['wallet'] as String,
      address: json['address'] as String,
      operationId: json['operation'] as String?,
    ),
  );

  @override
  Future<Result<void, ArkFailure>> saveTransfer(
    ArkAccountId account,
    ArkAutoswapTransfer? transfer,
  ) => _write(
    _key('transfer', account),
    transfer == null
        ? null
        : {
            'wallet': transfer.walletId,
            'address': transfer.address,
            'operation': transfer.operationId,
          },
  );
}
