import 'package:flutter_test/flutter_test.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Env extends Fake implements ActiveEnvironmentReader {
  Result<Environment, PreferencesFailure> res = const Ok(Environment.regtest);
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => res;
}

void main() {
  test('default receive flag is stored per network and fails closed', () async {
    final prev = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = prev);
    final env = _Env();
    final dr = PostApocalypseDefaultReceive(activeEnvironment: env);
    addTearDown(dr.dispose);

    expect(dr.enabled.value, isFalse);
    await dr.setEnabled(true);
    expect(dr.enabled.value, isTrue);
    final sp = SharedPreferencesAsync();
    expect(
      await sp.getBool('post_apocalypse.receives_by_default.regtest'),
      isTrue,
    );
    expect(
      await sp.getBool('post_apocalypse.receives_by_default.testnet'),
      isNull,
    );

    env.res = const Ok(Environment.testnet);
    expect(await dr.refresh(), isFalse);
    await dr.setEnabled(true);
    env.res = const Ok(Environment.regtest);
    expect(await dr.refresh(), isTrue);
    await dr.setEnabled(false);
    expect(
      await sp.getBool('post_apocalypse.receives_by_default.testnet'),
      isTrue,
    );

    env.res = const Err(PreferencesReadFailure('read failed'));
    expect(await dr.refresh(), isFalse);
  });
}
