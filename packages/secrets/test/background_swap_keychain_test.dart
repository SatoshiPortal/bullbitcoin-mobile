import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart' show backgroundSwapKeychain;
import 'package:secrets/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSecureStoragePlatform store;
  setUp(() => store = FakeSecureStoragePlatform()..install());

  test('reads a swap blob and the server credentials', () async {
    store.entries.addAll({
      'swap_liquidMainnet_abc': 'blob',
      'swap_server_credentials': 'credentials',
    });
    final keychain = backgroundSwapKeychain();

    String? value(Result<String?, SecretFailure> result) =>
        (result as Ok<String?, SecretFailure>).value;
    expect(value(await keychain.read('swap_liquidMainnet_abc')), 'blob');
    expect(
      value(await keychain.read('swap_server_credentials')),
      'credentials',
    );
  });

  test('never reads the swap master key or its index', () async {
    store.entries.addAll({
      'swap_master_key_mainnet': 'master',
      'swap_master_key_index_mainnet': '7',
    });
    final keychain = backgroundSwapKeychain();

    for (final key in [
      'swap_master_key_mainnet',
      'swap_master_key_index_mainnet',
    ]) {
      expect(
        await keychain.read(key),
        isA<Err<String?, SecretFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<BackgroundKeychainRefusedFailure>(),
        ),
      );
    }
  });

  test('writes and deletes nothing', () async {
    store.entries['swap_liquidMainnet_abc'] = 'blob';
    final keychain = backgroundSwapKeychain();

    expect(
      await keychain.write('swap_liquidMainnet_abc', 'other'),
      isA<Err<void, SecretFailure>>(),
    );
    expect(
      await keychain.delete('swap_liquidMainnet_abc'),
      isA<Err<void, SecretFailure>>(),
    );
    expect(store.entries['swap_liquidMainnet_abc'], 'blob');
  });
}
