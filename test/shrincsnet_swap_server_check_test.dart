import 'package:bb_mobile/shrincsnet_swap_server_check.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:swap_feature/swap_feature.dart';

final class _FakeSwapServerCheck implements SwapHomeServerCheck {
  int calls = 0;
  bool answer = true;

  @override
  Future<bool> reachable() async {
    calls++;
    return answer;
  }
}

final class _FakeEnvironmentReader implements ActiveEnvironmentReader {
  Result<Environment, PreferencesFailure> result = const Ok(
    Environment.mainnet,
  );

  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => result;
}

void main() {
  test(
    'returns true on testnet without calling the inner swap server check',
    () async {
      final inner = _FakeSwapServerCheck()..answer = false;
      final env = _FakeEnvironmentReader()
        ..result = const Ok(Environment.testnet);
      final check = ShrincsnetSwapServerCheck(inner, env);

      expect(await check.reachable(), isTrue);
      expect(inner.calls, 0);
    },
  );

  test('returns the inner check false result on mainnet', () async {
    final inner = _FakeSwapServerCheck()..answer = false;
    final env = _FakeEnvironmentReader()
      ..result = const Ok(Environment.mainnet);
    final check = ShrincsnetSwapServerCheck(inner, env);

    expect(await check.reachable(), isFalse);
    expect(inner.calls, 1);
  });

  test('delegates to the inner swap server check on regtest', () async {
    final inner = _FakeSwapServerCheck()..answer = true;
    final env = _FakeEnvironmentReader()
      ..result = const Ok(Environment.regtest);
    final check = ShrincsnetSwapServerCheck(inner, env);

    expect(await check.reachable(), isTrue);
    inner.answer = false;
    expect(await check.reachable(), isFalse);
    expect(inner.calls, 2);
  });

  test(
    'delegates to the inner check when reading the active environment fails',
    () async {
      final inner = _FakeSwapServerCheck()..answer = false;
      final env = _FakeEnvironmentReader()
        ..result = const Err(PreferencesReadFailure('read failed'));
      final check = ShrincsnetSwapServerCheck(inner, env);

      expect(await check.reachable(), isFalse);
      inner.answer = true;
      expect(await check.reachable(), isTrue);
      expect(inner.calls, 2);
    },
  );
}
