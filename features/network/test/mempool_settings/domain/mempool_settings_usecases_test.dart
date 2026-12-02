import 'package:flutter_test/flutter_test.dart';
import 'package:mempool/mempool.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/src/mempool_settings/domain/usecases/delete_custom_mempool_server_usecase.dart';
import 'package:network/src/mempool_settings/domain/usecases/load_mempool_server_data_usecase.dart';
import 'package:network/src/mempool_settings/domain/usecases/set_custom_mempool_server_usecase.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

class _Mempool extends Mock implements Mempool {}

class _MempoolServers extends Mock implements MempoolServerSettings {}

class _Preferences extends Mock implements ActiveEnvironmentReader {}

class _ServerFallback extends Fake implements MempoolServer {}

void main() {
  setUpAll(() {
    registerFallbackValue(BitcoinNetwork.mainnet);
    registerFallbackValue(_ServerFallback());
  });

  late _Mempool mempool;
  late _MempoolServers servers;
  late _Preferences preferences;

  setUp(() {
    mempool = _Mempool();
    servers = _MempoolServers();
    preferences = _Preferences();
    when(() => mempool.servers).thenReturn(servers);
  });

  void activeEnvironment(Environment environment) {
    when(
      preferences.readActiveEnvironment,
    ).thenAnswer((_) async => Ok<Environment, PreferencesFailure>(environment));
  }

  for (final (environment, selection, expected)
      in <(Environment, Network, Network)>[
        (Environment.regtest, BitcoinNetwork.mainnet, BitcoinNetwork.regtest),
        (Environment.regtest, LiquidNetwork.mainnet, LiquidNetwork.regtest),
        (Environment.mainnet, BitcoinNetwork.signet, BitcoinNetwork.signet),
        (Environment.testnet, BitcoinNetwork.signet, BitcoinNetwork.signet),
      ]) {
    test(
      'loading $selection on $environment fails before any server lookup',
      () async {
        activeEnvironment(environment);

        final result = await LoadMempoolServerDataUsecase(
          mempool,
          preferences,
        ).execute(selection);

        expect(
          result,
          isA<Err<MempoolServerSelection, MempoolFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<MempoolUnsupportedNetworkFailure>().having(
              (failure) => failure.network,
              'network',
              expected,
            ),
          ),
        );
        verifyNever(() => servers.fetch(network: any(named: 'network')));
      },
    );
  }

  test('saving a custom server on regtest fails before any store', () async {
    activeEnvironment(Environment.regtest);

    final result = await SetCustomMempoolServerUsecase(mempool, preferences)
        .execute(
          'custom.example.com',
          network: BitcoinNetwork.mainnet,
          enableSsl: true,
        );

    expect(
      result,
      isA<Err<void, MempoolFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<MempoolUnsupportedNetworkFailure>().having(
          (failure) => failure.network,
          'network',
          BitcoinNetwork.regtest,
        ),
      ),
    );
    verifyNever(() => servers.store(any()));
  });

  test('deleting a custom server on regtest fails before any trash', () async {
    activeEnvironment(Environment.regtest);

    final result = await DeleteCustomMempoolServerUsecase(
      mempool,
      preferences,
    ).execute(LiquidNetwork.mainnet);

    expect(
      result,
      isA<Err<void, MempoolFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<MempoolUnsupportedNetworkFailure>().having(
          (failure) => failure.network,
          'network',
          LiquidNetwork.regtest,
        ),
      ),
    );
    verifyNever(() => servers.trash(network: any(named: 'network')));
  });
}
