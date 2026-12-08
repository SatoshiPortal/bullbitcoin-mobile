import 'package:bull_logger/bull_logger.dart';
import 'package:electrum/electrum.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

import 'data/workmanager_runner.dart';
import 'domain/background_task_execution_result.dart';

typedef WalletRunInputs = ({
  Iterable<WalletKey> keys,
  Future<Result<bool, ElectrumFailure>> Function({
    required ElectrumServerNetwork network,
  })
  hasOnionServer,
  Future<BackgroundTaskHandler> Function() setupSync,
});

/// Resolve Tor requirements before invoking the writable setup.
Future<BackgroundTaskHandler> setupWalletRun({
  required bool useTorProxy,
  required Future<WalletRunInputs?> Function() readInputs,
}) async {
  if (useTorProxy) return _skipTorRequired();
  final inputs = await readInputs();
  if (inputs == null) return _retry;

  final networks = {
    for (final key in inputs.keys)
      // Signet has no Electrum catalog and is already refused by wallet sync.
      if (key.network.env != NetworkEnv.signet)
        ElectrumServerNetwork.fromNetworkEnv(
          key.network.env,
          isLiquid: key.network is LiquidNetwork,
        ),
  };
  for (final network in networks) {
    switch (await inputs.hasOnionServer(network: network)) {
      case Ok(value: true):
        return _skipTorRequired();
      case Ok():
        continue;
      case Err():
        return _retry;
    }
  }
  return inputs.setupSync();
}

BackgroundTaskHandler _skipTorRequired() {
  log.fine('background.sync.skipped.tor_required');
  return () async => const BackgroundTaskExecutionResult.success();
}

Future<BackgroundTaskExecutionResult> _retry() async =>
    const BackgroundTaskExecutionResult.retry();
