import 'dart:async';

import 'package:ark/funding.dart' show ArkFundingSigningGuard;
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_payjoin/migration.dart';
import 'package:bull_payjoin/setup.dart';
import 'package:fees/fees.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:get_it/get_it.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:sync/sync.dart';
import 'package:sync/write.dart';

import '../../transactions.dart';
import 'payjoin_blockchain_adapter.dart';
import 'payjoin_broadcast_wallet.dart';
import 'payjoin_transaction_adapter.dart';
import 'payjoin_wallet_adapter.dart';

void mountPayjoin(
  GetIt locator, {
  bool startRecovery = true,
  @visibleForTesting RegtestHostProfile? Function()? regtestHostProfileResolver,
  @visibleForTesting void Function(PayjoinBlockchainPort)? onBlockchainComposed,
}) {
  final runtime = RecoverablePayjoin(() async {
    // One engine serves every network and the ordinary and the targeted pass
    // of every session. The regtest operators are a per-build constant: a
    // hosted or untrusted stack only makes regtest operations unavailable,
    // and never falls back to the production directories.
    RegtestHostProfile? regtestHostProfile;
    try {
      regtestHostProfile =
          (regtestHostProfileResolver ??
          () => RegtestHostProfile.forNetwork(NetworkEnv.regtest))();
    } on ArgumentError {
      // Regtest is unavailable on this build, exactly as for an incomplete
      // hosted profile. Do not let its configuration revoke the shared
      // mainnet and testnet runtime.
      regtestHostProfile = null;
    }
    // It is built on the first pass, so a Payjoin open that never syncs does
    // not resolve the native writer; every call resolves its descriptor from
    // the catalog.
    ForegroundWalletSynchronization? openedWalletSync;
    ForegroundWalletSynchronization walletSync() =>
        openedWalletSync ??= ForegroundWalletSynchronization(
          locator<ElectrumSync>(),
          native: locator<WalletNativeRuntime>(),
        );
    Future<Result<PublicWalletDescriptor, SyncFailure>> descriptorOf(
      WalletKey key,
    ) async => locator<WalletCatalogPort>().find(key);
    late final blockchain = AppPayjoinBlockchainAdapter(
      locator<BroadcastObservationFollowUp>().wrap(
        (id, transaction, {required network, built, owner, replacing}) async =>
            switch (payjoinBroadcastWallet(
              await locator<SecretsInventory>().readWallet(id),
            )) {
              Ok(:final value) => locator<WalletNativeRuntime>().broadcast(
                value,
                transaction,
                network: network,
                built: built,
                owner: owner,
                replacing: replacing,
              ),
              Err(:final failure) => Err(failure),
            },
      ),
      broadcastImportedBitcoin: (transaction, {required network}) =>
          locator<WalletNativeRuntime>().broadcastImportedBitcoin(
            transaction,
            network: network,
          ),
    );
    // Test the actual composition even when Payjoin database opening is not
    // part of the fixture. Normal mounting still resolves this port lazily.
    onBlockchainComposed?.call(blockchain);
    return openPayjoin(
      regtestHostProfile: regtestHostProfile,
      admission: locator<RuntimeAdmission>(),
      cutover: locator<PayjoinCutover>(),
      wallet: PayjoinWalletAdapter(
        locator<Secrets>(),
        locator<WalletNativeRuntime>().wallet,
        (key) async =>
            (await locator<WalletNativeRuntime>().spendStatus(key))
                .fold((value) => value, (_) => BitcoinSpendStatus.unavailable),
        locator<SecretsInventory>(),
        locator<ArkFundingSigningGuard>(),
      ),
      blockchain: blockchain,
      fees: locator<Fees>().payjoin,
      transactions: AppPayjoinTransactionAdapter(
        locator<SecretsInventory>(),
        locator<Transactions>(),
        synchronize: (key) async => switch (await descriptorOf(key)) {
          Ok(:final value) => walletSync().execute(value),
          Err(:final failure) => Err(failure),
        },
        synchronizeTargeted: (key, targets) async =>
            switch (await descriptorOf(key)) {
              Ok(:final value) => walletSync().executeTargeted(
                value,
                targets: targets,
              ),
              Err(:final failure) => Err(failure),
            },
        finished: locator<ElectrumSync>().finished.map((event) => event.key),
        protectSpend: (id, txid) async =>
            switch (await locator<SecretsInventory>().readWallet(id)) {
              Ok(:final value) =>
                (await locator<WalletNativeRuntime>().protectObservedSpend(
                  WalletKey(id: value.id, network: value.network),
                  txid,
                )).fold((protected) => protected, (_) => false),
              Err() => false,
            },
      ),
      labels: locator<PayjoinLabelsPort>(),
      admitInputs:
          ({
            required walletId,
            required network,
            required inputs,
            required sessionId,
            required persist,
          }) async =>
              switch (await locator<WalletNativeRuntime>().reservePayjoinInputs(
                WalletKey(id: walletId, network: network),
                inputs: inputs,
                sessionId: sessionId,
                persist: persist,
              )) {
                Ok() => const Ok(null),
                Err(:final failure) => Err(
                  PayjoinSpendBlockedFailure(busy: failure is SyncBusyFailure),
                ),
              },
      log: const AppPayjoinLogAdapter(),
      codec: const AppPayjoinCodecAdapter(),
    );
  });
  _registerRoles(locator, runtime.payjoin);
  locator.registerSingleton<PayjoinLifecycle>(
    runtime,
    dispose: (value) => value.dispose(),
  );

  // Opening the package database and resuming sessions must not delay
  // runApp. Background isolates (workmanager handler) register the roles
  // but must NOT start recovery: the engine's own invariant is that only
  // the foreground composition root resumes sessions.
  if (startRecovery) {
    unawaited(
      Future<void>(() async {
        await runtime.resume();
      }),
    );
  }
}

void _registerRoles(GetIt locator, Payjoin payjoin) {
  locator.registerSingleton<Payjoin>(payjoin);
  locator.registerSingleton<PayjoinSender>(payjoin.sender);
  locator.registerSingleton<PayjoinReceiver>(payjoin.receiver);
  locator.registerSingleton<PayjoinSessions>(payjoin.sessions);
  locator.registerSingleton<PayjoinPolicyAccess>(payjoin.policy);
  locator.registerSingleton<PayjoinDiagnostics>(payjoin.diagnostics);
  // Sync reads the reservations through the owner's own sessions role.
  locator.registerSingleton<InputReservationPort>(
    PayjoinInputReservationAdapter(payjoin.sessions),
  );
}
