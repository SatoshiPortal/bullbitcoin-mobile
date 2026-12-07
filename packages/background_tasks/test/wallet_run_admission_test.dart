import 'dart:io';

import 'package:background_tasks/background_tasks.dart';
import 'package:background_tasks/src/wallet_run_admission.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:electrum/electrum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

const _skipLabel = 'background.sync.skipped.tor_required';
const _bitcoin = ElectrumServerNetwork.bitcoinMainnet;
const _liquid = ElectrumServerNetwork.liquidMainnet;

void main() {
  setUp(() {
    final directory = Directory.systemTemp.createTempSync('wallet-admission-');
    log = Logger.replace(directory: directory, background: true);
    addTearDown(() async {
      await log.deleteLogs();
      directory.deleteSync(recursive: true);
    });
  });

  test(
    'enabled persisted external proxy skips before opening wallet inputs',
    () async {
      final fixture = _Run();
      final result = await fixture.run(useTorProxy: true);

      await _expectSkipped(result, fixture);
      expect(fixture.inputReads, 0);
    },
  );

  test('an active onion on any wallet network skips the entire run', () async {
    final fixture = _Run(
      networks: [BitcoinNetwork.mainnet, LiquidNetwork.mainnet],
      servers: {
        _bitcoin: const [ElectrumServerUrl('ssl://electrum.example:50002')],
        _liquid: const [ElectrumServerUrl('ssl://hidden.onion.:50002')],
      },
    );
    final result = await fixture.run();

    await _expectSkipped(result, fixture);
    expect(fixture.networkReads, [_bitcoin, _liquid]);
  });

  for (final downstream in [
    const BackgroundTaskExecutionResult.success(),
    const BackgroundTaskExecutionResult.retry(),
  ]) {
    test(
      'clearnet passes through the sync ${downstream.status.name}',
      () async {
        final fixture = _Run(
          networks: [BitcoinNetwork.mainnet, BitcoinNetwork.mainnet],
          servers: {
            _bitcoin: const [ElectrumServerUrl('ssl://electrum.example:50002')],
            _liquid: const [ElectrumServerUrl('ssl://unused.onion:50002')],
          },
          downstream: downstream,
        );
        expect(await fixture.run(), same(downstream));
        expect(fixture.syncCalls, 1);
        expect(fixture.queueOpens, 1);
      },
    );
  }
}

Future<void> _expectSkipped(
  BackgroundTaskExecutionResult result,
  _Run fixture,
) async {
  expect(
    (result.status, result.shouldRetry, fixture.syncCalls, fixture.queueOpens),
    (BackgroundTaskExecutionStatus.success, false, 0, 0),
  );
  await log.flush();
  expect(_skipLabel.allMatches(log.logsFile.readAsStringSync()), hasLength(1));
}

final class _Run {
  final List<Network> networks;
  final Map<ElectrumServerNetwork, List<ElectrumServerUrl>> servers;
  final BackgroundTaskExecutionResult downstream;
  final networkReads = <ElectrumServerNetwork>[];
  int inputReads = 0;
  int queueOpens = 0;
  int syncCalls = 0;

  _Run({
    this.networks = const [BitcoinNetwork.mainnet],
    this.servers = const {},
    this.downstream = const BackgroundTaskExecutionResult.retry(),
  });

  Future<BackgroundTaskExecutionResult> run({bool useTorProxy = false}) async {
    final handler = await setupWalletRun(
      useTorProxy: useTorProxy,
      readInputs: () async {
        inputReads++;
        return (
          keys: [
            for (final (index, network) in networks.indexed)
              WalletKey(id: 'wallet-$index', network: network),
          ],
          hasOnionServer: ({required ElectrumServerNetwork network}) async {
            networkReads.add(network);
            return Ok<bool, ElectrumFailure>(
              servers[network]?.any((url) => url.isOnion) ?? false,
            );
          },
          setupSync: () async {
            queueOpens++;
            return () async {
              syncCalls++;
              return downstream;
            };
          },
        );
      },
    );
    return handler();
  }
}
