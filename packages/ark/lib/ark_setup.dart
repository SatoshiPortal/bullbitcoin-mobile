/// Privileged composition surface; never re-export from the feature facade.
library;

export 'src/domain/ark_execution_policy.dart';
export 'src/domain/ark_board_abandonment_port.dart';
export 'src/domain/ark_exit_observer_port.dart';

import 'ark.dart';
import 'src/domain/ark_execution_policy.dart';
import 'src/domain/ark_board_abandonment_port.dart';
import 'src/domain/ark_exit_observer_port.dart';
import 'src/data/bark_ark_client.dart';
import 'src/data/ark_chain_preflight.dart';
import 'src/data/scuttle_native_opener.dart';

/// The co-signers the app looks for on refreshed VTXOs: compressed public keys separated by commas, and how many must have signed.
const _cosigners = String.fromEnvironment('BULL_ARK_REGTEST_COSIGNERS');
const _minimumCosigners = int.fromEnvironment(
  'BULL_ARK_REGTEST_MINIMUM_COSIGNERS',
  defaultValue: 1,
);

ArkClient createArkClient({
  required String storagePath,
  required ArkChildProviderPort childProvider,
  required ArkTransactionVerifierPort transactionVerifier,
  required ArkExecutionPolicyPort executionPolicy,
  ArkBoardAbandonmentPort? boardAbandonment,
  ArkExitObserverPort? exitObserver,
  ArkExecutionMode executionMode = ArkExecutionMode.foreground,
  ArkStageBudget stageBudget = const ArkUnlimitedStageBudget(),
}) => BarkArkClient(
  storagePath: storagePath,
  childProvider: childProvider,
  transactionVerifier: transactionVerifier,
  executionPolicy: executionPolicy,
  boardAbandonment: boardAbandonment,
  exitObserver: exitObserver,
  executionMode: executionMode,
  stageBudget: stageBudget,
  opener: ScuttleNativeOpener(
    cosigners: _cosigners.isEmpty ? const [] : _cosigners.split(','),
    minimumCosigners: _minimumCosigners,
  ),
  preflight: const HttpArkChainPreflight(),
);
