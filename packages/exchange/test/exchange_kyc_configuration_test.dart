import 'package:exchange/exchange.dart';
import 'package:exchange/setup.dart';
import 'package:exchange/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

class _Preferences extends Mock implements Preferences {}

final class _UnreadableStorage extends InMemoryExchangeCredentialStorage {
  @override
  Future<ExchangeBasicAuthValues> readBasicAuth() async =>
      throw const FormatException();
}

void main() {
  final mainnet = Uri.parse('https://verify.example.invalid');
  final testnet = Uri.parse('https://verify-testnet.example.invalid');

  Exchange open(
    Result<Environment, PreferencesFailure> environment, {
    InMemoryExchangeCredentialStorage? storage,
    Uri? regtest,
  }) {
    storage ??= InMemoryExchangeCredentialStorage()
      ..username = 'test-user'
      ..password = 'test-password';
    final preferences = _Preferences();
    when(preferences.readActiveEnvironment)
        .thenAnswer((_) async => environment);
    final exchange = Exchange.open(
      mainnetEndpoint: mainnet,
      testnetEndpoint: testnet,
      readSession: () async => fail('KYC must not read a session key'),
      sessionPreferences: preferences,
      basicAuth: ExchangeCredentials.openBasicAuth(storage),
      regtestBasicAuth: ExchangeCredentials.openRegtestBasicAuth(storage),
      kyc: (mainnetUrl: mainnet, testnetUrl: testnet, regtestUrl: regtest),
    );
    addTearDown(exchange.close);
    return exchange;
  }

  test('testnet authentication is never sent to mainnet', () async {
    final result = await open(const Ok(Environment.mainnet)).loadKyc();
    expect(
      result,
      isA<Ok<ExchangeKycConfiguration, ExchangeFailure>>().having(
        (ok) => ok.value,
        'configuration',
        (url: mainnet, basicAuth: null),
      ),
    );
  });

  test('testnet configuration carries complete credentials', () async {
    final result = await open(const Ok(Environment.testnet)).loadKyc();
    expect(
      result,
      isA<Ok<ExchangeKycConfiguration, ExchangeFailure>>().having(
        (ok) => ok.value,
        'configuration',
        (
          url: testnet,
          basicAuth: (username: 'test-user', password: 'test-password'),
        ),
      ),
    );
  });

  test('a half-stored credential is not sent', () async {
    final result = await open(
      const Ok(Environment.testnet),
      storage: InMemoryExchangeCredentialStorage()..username = 'test-user',
    ).loadKyc();
    expect(
      result,
      isA<Ok<ExchangeKycConfiguration, ExchangeFailure>>().having(
        (ok) => ok.value,
        'configuration',
        (url: testnet, basicAuth: null),
      ),
    );
  });

  test('regtest carries its own login, never the testnet one', () async {
    final regtest = Uri.parse('https://app.regtest.bull-wallet.com/kyc');
    final storage = InMemoryExchangeCredentialStorage()
      ..username = 'test-user'
      ..password = 'test-password';
    Future<Object> load() async => (await open(
      const Ok(Environment.regtest),
      storage: storage,
      regtest: regtest,
    ).loadKyc()).fold((value) => value, (failure) => failure);

    expect(await load(), isA<ExchangeServerLoginFailure>());

    await storage.writeRegtestBasicAuth(username: 'reg', password: 'secret');
    expect(await load(), (
      url: regtest,
      basicAuth: (username: 'reg', password: 'secret'),
    ));
  });

  test('another regtest exchange never gets the saved login', () async {
    final other = Uri.parse('https://exchange.example.invalid/kyc');
    final result = await open(
      const Ok(Environment.regtest),
      storage: InMemoryExchangeCredentialStorage()
        ..regtestUsername = 'reg'
        ..regtestPassword = 'secret',
      regtest: other,
    ).loadKyc();
    expect(result.fold((value) => value, (failure) => failure), (
      url: other,
      basicAuth: null,
    ));
  });

  test('a regtest without an exchange has no verification page', () async {
    final result = await open(
      const Ok(Environment.regtest),
      storage: InMemoryExchangeCredentialStorage()
        ..regtestUsername = 'reg'
        ..regtestPassword = 'secret',
    ).loadKyc();
    expect(
      result,
      isA<Err<ExchangeKycConfiguration, ExchangeFailure>>().having(
        (err) => err.failure,
        'failure',
        isA<ExchangeUnsupportedNetworkFailure>(),
      ),
    );
  });

  test('a preference read failure produces a typed failure', () async {
    final result = await open(const Err(PreferencesReadFailure())).loadKyc();
    expect(
      result,
      isA<Err<ExchangeKycConfiguration, ExchangeFailure>>().having(
        (err) => err.failure,
        'failure',
        isA<ExchangeUnexpectedFailure>(),
      ),
    );
  });

  test('an unreadable credential store is reported, not emptied', () async {
    final result = await open(
      const Ok(Environment.testnet),
      storage: _UnreadableStorage(),
    ).loadKyc();
    expect(
      result,
      isA<Err<ExchangeKycConfiguration, ExchangeFailure>>().having(
        (err) => err.failure,
        'failure',
        isA<ExchangeCredentialReadFailure>(),
      ),
    );
  });
}
