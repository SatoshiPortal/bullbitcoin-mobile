import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mempool/mempool.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/src/mempool_settings/domain/usecases/check_mempool_server_status_usecase.dart';
import 'package:network/src/mempool_settings/domain/usecases/delete_custom_mempool_server_usecase.dart';
import 'package:network/src/mempool_settings/domain/usecases/load_mempool_server_data_usecase.dart';
import 'package:network/src/mempool_settings/domain/usecases/set_custom_mempool_server_usecase.dart';
import 'package:network/src/mempool_settings/presentation/mempool_settings_cubit.dart';
import 'package:network/src/mempool_settings/presentation/mempool_server_row.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

class _LoadData extends Mock implements LoadMempoolServerDataUsecase {}

class _Mempool extends Mock implements Mempool {}

class _MempoolServers extends Mock implements MempoolServerSettings {}

class _Preferences extends Mock implements ActiveEnvironmentReader {}

class _SetCustom extends Mock implements SetCustomMempoolServerUsecase {}

class _DeleteCustom extends Mock implements DeleteCustomMempoolServerUsecase {}

/// Answers each probe only when the test completes the matching completer.
class _CheckStatus implements CheckMempoolServerStatusUsecase {
  final probes = <String, List<Completer<bool>>>{};

  @override
  Future<bool> execute(MempoolServer server) {
    final probe = Completer<bool>();
    (probes[server.url] ??= []).add(probe);
    return probe.future;
  }

  /// Completes the [index]th probe of [url], the latest one by default.
  void answer(String url, {int? index, bool online = true}) {
    final sent = probes[url];
    if (sent == null || sent.isEmpty) return;
    sent[index ?? sent.length - 1].complete(online);
  }
}

class _Server extends Fake implements MempoolServer {
  @override
  final String url;
  @override
  final Network network;
  @override
  final bool isCustom;

  _Server(this.url, this.network, {this.isCustom = false});
}

void main() {
  setUpAll(() => registerFallbackValue(BitcoinNetwork.mainnet));

  late _LoadData loadData;
  late _SetCustom setCustom;
  late _DeleteCustom deleteCustom;
  late _CheckStatus validator;
  late MempoolSettingsCubit cubit;

  setUp(() {
    loadData = _LoadData();
    setCustom = _SetCustom();
    deleteCustom = _DeleteCustom();
    validator = _CheckStatus();
    when(() => loadData.execute(any())).thenAnswer((invocation) async {
      final network = invocation.positionalArguments.first as Network;
      final liquid = network is LiquidNetwork;
      return Ok(
        MempoolServerSelection(
          defaultServer: liquid
              ? _Server('liquid.example', LiquidNetwork.testnet)
              : _Server('bitcoin.example', BitcoinNetwork.testnet),
          customServer: liquid
              ? null
              : _Server(
                  'custom.example',
                  BitcoinNetwork.testnet,
                  isCustom: true,
                ),
        ),
      );
    });
    when(() => deleteCustom.execute(any()))
        .thenAnswer((_) async => const Ok(null));
    cubit = MempoolSettingsCubit(
      loadDataUsecase: loadData,
      setCustomServerUsecase: setCustom,
      deleteCustomServerUsecase: deleteCustom,
      checkStatusUsecase: validator,
    );
  });

  test('opening the screen probes the listed servers', () async {
    await cubit.loadData();
    validator.answer('bitcoin.example');
    await pumpEventQueue();

    expect(cubit.state.defaultServer?.status, MempoolServerStatus.online);
    await cubit.close();
  });

  test(
    'a regtest environment fails without falling back to a mainnet server',
    () async {
      final mempool = _Mempool();
      final servers = _MempoolServers();
      final preferences = _Preferences();
      when(() => mempool.servers).thenReturn(servers);
      when(preferences.readActiveEnvironment).thenAnswer(
        (_) async =>
            const Ok<Environment, PreferencesFailure>(Environment.regtest),
      );

      final regtestCubit = MempoolSettingsCubit(
        loadDataUsecase: LoadMempoolServerDataUsecase(mempool, preferences),
        setCustomServerUsecase: setCustom,
        deleteCustomServerUsecase: deleteCustom,
        checkStatusUsecase: validator,
      );

      await regtestCubit.loadData(chain: MempoolSettingsChain.bitcoin);

      expect(
        regtestCubit.state.failure,
        isA<MempoolUnsupportedNetworkFailure>().having(
          (failure) => failure.network,
          'network',
          BitcoinNetwork.regtest,
        ),
      );
      expect(regtestCubit.state.defaultServer, isNull);
      expect(regtestCubit.state.customServer, isNull);
      verifyNever(() => servers.fetch(network: any(named: 'network')));
      await regtestCubit.close();
    },
  );

  test('a late probe never puts the other network back on screen', () async {
    await cubit.loadData();
    await cubit.loadData(chain: MempoolSettingsChain.liquid);
    validator.answer('bitcoin.example');
    await pumpEventQueue();

    expect(cubit.state.defaultServer?.server.url, 'liquid.example');
    await cubit.close();
  });

  test('a late probe never brings a deleted custom server back', () async {
    await cubit.loadData();
    await cubit.deleteCustomServer();
    validator.answer('custom.example');
    await pumpEventQueue();

    expect(cubit.state.customServer, isNull);
    await cubit.close();
  });

  test('an older probe never overwrites a newer answer', () async {
    await cubit.loadData();
    final refreshing = cubit.refresh();
    await pumpEventQueue();
    validator.answer('bitcoin.example');
    await pumpEventQueue();
    validator.answer('bitcoin.example', index: 0, online: false);
    validator.answer('custom.example');
    await refreshing;

    expect(cubit.state.defaultServer?.status, MempoolServerStatus.online);
    await cubit.close();
  });

  test('a probe answering after the screen closed is ignored', () async {
    await cubit.loadData();
    await cubit.close();
    validator.answer('bitcoin.example');
    await pumpEventQueue();

    expect(cubit.isClosed, isTrue);
  });

  test('keeps the resolved network and reuses it for writes', () async {
    when(
      () => setCustom.execute(
        any(),
        network: any(named: 'network'),
        enableSsl: any(named: 'enableSsl'),
      ),
    ).thenAnswer((_) async => const Ok(null));

    await cubit.loadData(chain: MempoolSettingsChain.liquid);
    expect(cubit.state.network, LiquidNetwork.testnet);

    await cubit.setCustomServer('custom.example');
    verify(
      () => setCustom.execute(
        'custom.example',
        network: LiquidNetwork.testnet,
        enableSsl: true,
      ),
    ).called(1);

    await cubit.deleteCustomServer();
    verify(() => deleteCustom.execute(LiquidNetwork.testnet)).called(1);
    await cubit.close();
  });

  group('concurrent loads', () {
    late Map<Network, Completer<Result<MempoolServerSelection, MempoolFailure>>>
    pending;

    setUp(() {
      pending = {};
      when(() => loadData.execute(any())).thenAnswer((invocation) {
        final network = invocation.positionalArguments.first as Network;
        final completer = pending[network];
        if (completer == null) {
          // Fail fast: an unexpected load must not leave the test waiting on a
          // future nobody completes.
          throw StateError('No pending load for $network');
        }
        return completer.future;
      });
    });

    MempoolServerSelection selection(Network network, String url) =>
        MempoolServerSelection(
          defaultServer: _Server(url, network),
          customServer: null,
        );

    Completer<Result<MempoolServerSelection, MempoolFailure>> pendingLoad(
      Network network,
    ) {
      final completer =
          Completer<Result<MempoolServerSelection, MempoolFailure>>();
      pending[network] = completer;
      return completer;
    }

    test('a late load never replaces the newer selected chain', () async {
      final liquid = pendingLoad(LiquidNetwork.mainnet);
      final bitcoin = pendingLoad(BitcoinNetwork.mainnet);
      final liquidLoad = cubit.loadData(chain: MempoolSettingsChain.liquid);
      final bitcoinLoad = cubit.loadData(chain: MempoolSettingsChain.bitcoin);

      bitcoin.complete(
        Ok(selection(BitcoinNetwork.testnet, 'bitcoin.example')),
      );
      await bitcoinLoad;
      expect(cubit.state.network, BitcoinNetwork.testnet);

      liquid.complete(Ok(selection(LiquidNetwork.testnet, 'liquid.example')));
      await liquidLoad;

      expect(cubit.state.network, BitcoinNetwork.testnet);
      expect(cubit.state.defaultServer?.server.url, 'bitcoin.example');
      expect(cubit.state.isLoading, isFalse);

      await cubit.deleteCustomServer();
      verify(() => deleteCustom.execute(BitcoinNetwork.testnet)).called(1);
      verifyNever(() => deleteCustom.execute(LiquidNetwork.testnet));
      await cubit.close();
    });

    test('a late failed load never replaces the newer state', () async {
      final liquid = pendingLoad(LiquidNetwork.mainnet);
      final bitcoin = pendingLoad(BitcoinNetwork.mainnet);
      final liquidLoad = cubit.loadData(chain: MempoolSettingsChain.liquid);
      final bitcoinLoad = cubit.loadData(chain: MempoolSettingsChain.bitcoin);

      bitcoin.complete(
        Ok(selection(BitcoinNetwork.testnet, 'bitcoin.example')),
      );
      await bitcoinLoad;

      liquid.complete(
        const Err(MempoolLoadFailure(MempoolServerKind.defaultServer)),
      );
      await liquidLoad;

      expect(cubit.state.network, BitcoinNetwork.testnet);
      expect(cubit.state.failure, isNull);
      await cubit.close();
    });

    test('a stale load never clears the newer loading flag', () async {
      final liquid = pendingLoad(LiquidNetwork.mainnet);
      final bitcoin = pendingLoad(BitcoinNetwork.mainnet);
      final liquidLoad = cubit.loadData(chain: MempoolSettingsChain.liquid);
      final bitcoinLoad = cubit.loadData(chain: MempoolSettingsChain.bitcoin);

      liquid.complete(Ok(selection(LiquidNetwork.testnet, 'liquid.example')));
      await liquidLoad;
      expect(cubit.state.isLoading, isTrue);

      bitcoin.complete(
        Ok(selection(BitcoinNetwork.testnet, 'bitcoin.example')),
      );
      await bitcoinLoad;
      expect(cubit.state.isLoading, isFalse);
      await cubit.close();
    });
  });
}
