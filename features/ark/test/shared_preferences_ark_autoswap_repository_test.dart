import 'package:bull_ark/src/data/shared_preferences_ark_autoswap_repository.dart';
import 'package:bull_ark/src/domain/ark_autoswap_settings.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'ark_operations_test.dart' show account;

void main() {
  late SharedPreferencesArkAutoswapRepository repository;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    repository = SharedPreferencesArkAutoswapRepository();
  });

  test('settings and transfer survive a restart', () async {
    // On for everyone until changed.
    final initial = await repository.settings(account());
    expect(
      (initial as Ok<ArkAutoswapSettings, ArkFailure>).value.active,
      isTrue,
    );
    await repository.saveSettings(
      account(),
      const ArkAutoswapSettings(
        enabled: true,
        triggerSats: 800000,
        targetSats: 300000,
        maxFeePercent: 1.5,
        recipientWalletId: 'savings',
      ),
    );
    await repository.saveTransfer(
      account(),
      const ArkAutoswapTransfer(
        walletId: 'savings',
        address: 'bcrt1q',
        operationId: 'op',
      ),
    );
    final again = SharedPreferencesArkAutoswapRepository();
    final settings = (await again.settings(
      account(),
    ) as Ok<ArkAutoswapSettings, ArkFailure>).value;
    expect(
      (
        settings.enabled,
        settings.triggerSats,
        settings.targetSats,
        settings.maxFeePercent,
        settings.recipientWalletId,
      ),
      (true, 800000, 300000, 1.5, 'savings'),
    );
    final transfer = (await again.transfer(
      account(),
    ) as Ok<ArkAutoswapTransfer?, ArkFailure>).value;
    expect(
      (transfer?.walletId, transfer?.address, transfer?.operationId),
      ('savings', 'bcrt1q', 'op'),
    );
    await again.saveTransfer(account(), null);
    expect((await again.transfer(account()) as Ok).value, isNull);
  });

  test('a damaged record is a failure, not the defaults', () async {
    await repository.saveSettings(
      account(),
      const ArkAutoswapSettings(enabled: true),
    );
    final preferences = SharedPreferencesAsync();
    final key = (await preferences.getKeys()).single;
    for (final damaged in ['{', '[]', '{"enabled":"yes"}']) {
      await preferences.setString(key, damaged);
      expect(await repository.settings(account()), isA<Err>());
    }
  });
}
