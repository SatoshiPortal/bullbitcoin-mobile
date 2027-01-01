import 'dart:typed_data';

import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark/src/domain/ark_execution_policy.dart'
    show
        ArkChildProviderPort,
        ArkExecutionPolicyPort,
        ArkExecutionMode,
        ArkStageBudget;
import 'package:ark/src/data/ark_chain_preflight.dart';
import 'package:ark/src/data/ark_claim_delivery.dart';
import 'package:ark/src/data/ark_native_session.dart';
import 'package:primitives/primitives.dart';

final class FakeChild implements ArkChildProviderPort {
  int calls = 0;
  int batchAdmissions = 0;
  int? refuseBatchAt;
  bool failOnce = false;
  @override
  Future<Result<void, ArkWalletFailure>> admitBatch(
    ArkAccountId account,
  ) async {
    final index = batchAdmissions++;
    return index == refuseBatchAt
        ? const Err(ArkRenewalNotPermittedFailure())
        : const Ok(null);
  }

  @override
  Future<Result<T, ArkWalletFailure>> withChild<T>(
    ArkAccountId account,
    Future<Result<T, ArkWalletFailure>> Function(String, Fingerprint) action,
  ) {
    calls++;
    if (failOnce) {
      failOnce = false;
      return Future.value(const Err(ArkUnavailableFailure()));
    }
    return action('test-provider-placeholder', Fingerprint('53bdf6b1'));
  }
}

final class FakePolicy implements ArkExecutionPolicyPort {
  bool allowed = true;
  @override
  bool mayRun(ArkAccountId account, ArkExecutionMode mode) => allowed;
}

final class FakeBudget implements ArkStageBudget {
  bool allowed = true;
  @override
  bool get mayAdmitNextStage => allowed;
}

final class FakePreflight implements ArkChainPreflight {
  int calls = 0;
  int failuresRemaining = 0;
  Future<void> Function()? beforeSelect;
  bool primaryUnreachable = false;
  final List<Uri?> requiredSources = [];
  @override
  Future<Result<Uri, ArkWalletFailure>> select(
    ArkAccountConfig config, {
    Uri? requiredSource,
    int? minimumTip,
  }) async {
    calls++;
    requiredSources.add(requiredSource);
    final wait = beforeSelect;
    if (wait != null) {
      await wait();
    }
    if (failuresRemaining > 0) {
      failuresRemaining--;
      return const Err(ArkUnavailableFailure());
    }
    if (primaryUnreachable) {
      if (requiredSource == config.primaryEsploraUrl) {
        return const Err(
          ArkUnavailableFailure(ArkFailureReason.chainUnreachable),
        );
      }
      return Ok(
        requiredSource ?? config.fallbackEsploraUrl ?? config.primaryEsploraUrl,
      );
    }
    return Ok(requiredSource ?? config.primaryEsploraUrl);
  }
}

final class FakeOpener implements ArkNativeOpener {
  Set<String> scheduledRefreshes = {};
  bool failScheduledRefreshes = false;
  bool exists = false;
  ArkRecoveryStatus recovery = ArkRecoveryStatus.complete;
  bool failBeforeRecoveryCallback = false;
  bool failInitialScan = false;
  int opens = 0;
  int addresses = 0;
  int creates = 0;
  int closes = 0;
  Future<void> Function()? beforeClose;
  int executes = 0;
  int broadcasts = 0;
  int preparations = 0;
  int claimFee = 10;
  List<String> claimReserveInputs = [];
  List<String>? claimableIds;
  List<ArkExit> exitDetails = [];
  int registrations = 0;
  int fundings = 0;
  int boardExpiry = 2000;
  int paymentFee = 10;
  int tip = 100;
  String? liveBoardTipHash;
  bool offboardSession = false;

  /// Opens a session whose server pays expired VTXOs to the reserve.
  bool expiryPayouts = false;
  bool paidPayout = false;
  String? payoutAddress = 'payout-address';
  ArkExpiryPayoutSweep? Function(List<String> outpoints, String destination)?
  payoutSweep;
  int advances = 0;
  ArkExitFees exitFees = ArkExitFees.none;
  final paidExits = <String>[];

  /// Runs right after a quote is priced, e.g. to mine a block before its
  /// confirmation.
  void Function()? afterEstimate;
  bool failExecute = false;
  bool requireBoardServerInfo = false;
  final boardServerEvents = <String>[];
  Future<ArkClaimTransaction> Function(ArkQuote)? claimPreparer;
  bool reconcileSuccess = false;
  bool missingVtxos = false;
  List<ArkVtxo>? inventoryOverride;
  bool observationStale = false;
  Sats pendingAmount = Sats.zero;
  Sats? pendingBoardBalance;
  List<ArkPendingBoard> pendingBoards = [];
  ArkSectionCompleteness inventoryCompleteness =
      ArkSectionCompleteness.complete;
  ArkRenewalStatus renewalStatus = ArkRenewalStatus.due;
  bool spentWithoutEvidence = false;
  List<ArkMovement> movementEvidence = [];
  String? failingStage;
  Completer<void>? stageEntered;
  Completer<void>? releaseStage;
  void Function(String)? afterStage;
  static final firstId = '${'a' * 64}:0';
  static final secondId = '${'b' * 64}:1';
  List<String> claimActual = [firstId];
  List<String> claimSkipped = [];
  @override
  bool datadirExists(String path) => exists;
  int setAsides = 0;
  @override
  void setAside(String path) {
    setAsides++;
    exists = false;
  }

  /// The VTXOs of payments the library saved and has not finished.
  Set<String> pendingPaymentInputs = {};
  @override
  Future<ArkNativeSession> open({
    required ArkAccountConfig config,
    required String datadir,
    required String mnemonic,
    required Fingerprint childFingerprint,
    required Uri chainSource,
    required bool create,
    required String? expectedFingerprint,
    required bool nativePreviouslyAdmitted,
    required void Function() onNativeAdmission,
    required ArkStageRunner stages,
    required void Function() onOnchainOpened,
    required void Function(ArkRecoveryStatus recovery, String fingerprint)
    onOpened,
  }) async {
    return stages.run('open', () async {
      if (nativePreviouslyAdmitted && !exists) {
        throw const ArkBoundaryException(ArkRecoveryRequiredFailure());
      }
      onNativeAdmission();
      opens++;
      final created = create && !exists;
      if (created) creates++;
      exists = true;
      onOnchainOpened();
      if (failBeforeRecoveryCallback) {
        failBeforeRecoveryCallback = false;
        throw Exception('open interrupted');
      }
      onOpened(created ? recovery : ArkRecoveryStatus.notRun, 'cafefeed');
      if (offboardSession) {
        return FakeOffboardSession(this, config, stages);
      }
      if (expiryPayouts) {
        return FakeExpiryPayoutSession(this, config, stages);
      }
      return liveBoardTipHash == null
          ? FakeSession(this, config, stages)
          : FakeLiveBoardSession(this, config, stages);
    });
  }
}

final class FakeSession implements ArkNativeSession {
  final FakeOpener owner;
  final ArkAccountConfig config;
  final ArkStageRunner stages;
  bool serverReady = false;
  FakeSession(this.owner, this.config, this.stages);
  @override
  Future<void> close() async {
    await owner.beforeClose?.call();
    owner.closes++;
  }

  @override
  Future<Set<String>> pendingPaymentInputs() async =>
      owner.pendingPaymentInputs;

  @override
  Future<void> synchronizeStage(String name) => stages.run(name, () async {
    if (name == 'ark' && owner.stageEntered != null) {
      owner.stageEntered?.complete();
      await owner.releaseStage?.future;
    }
    if (owner.requireBoardServerInfo && name == 'server') {
      owner.boardServerEvents.add('server');
    }
    if (owner.failingStage == name) throw Exception('stage refused');
    if (name == 'server') serverReady = true;
    if (name == 'initial-scan' && owner.failInitialScan) {
      owner.failInitialScan = false;
      throw Exception('scan failure');
    }
    owner.afterStage?.call(name);
  });
  @override
  Future<ArkSnapshot> observe({
    required ArkAccountId account,
    required int revision,
    required DateTime now,
    required Uri chainSource,
    required List<ArkOperation> operations,
    required ArkRecoveryStatus previousRecovery,
  }) => stages.run('observe', () async {
    if (owner.failingStage == 'observe') {
      throw Exception('observation unavailable');
    }
    if (owner.requireBoardServerInfo) owner.boardServerEvents.add('observe');
    return ArkSnapshot(
      serverInfo: owner.requireBoardServerInfo && serverReady
          ? ArkServerInfo(
              publicKey: 'server-key',
              minimumBoard: Sats.fromInt(1000),
            )
          : null,
      account: account,
      revision: revision,
      observedAt: now,
      tipHeight: owner.tip,
      stale: owner.observationStale,
      spendable: Sats.fromInt(20000),
      pending: owner.pendingAmount,
      pendingBoardBalance: owner.pendingBoardBalance,
      confirmedReserve: Sats.fromInt(5000),
      vtxos:
          owner.inventoryOverride ??
          (owner.missingVtxos
              ? []
              : [
                  for (final id in [FakeOpener.firstId, FakeOpener.secondId])
                    ArkVtxo(
                      id: id,
                      amount: Sats.fromInt(10000),
                      expiryHeight: 1100,
                      state: owner.spentWithoutEvidence
                          ? ArkVtxoState.spent
                          : ArkVtxoState.spendable,
                    ),
                ]),
      recovery: previousRecovery,
      renewal: owner.renewalStatus,
      exits: owner.exitDetails.isEmpty
          ? ArkExitStatus.none
          : ArkExitStatus.claimable,
      exitDetails: owner.exitDetails,
      obligations: ArkObligationStatus.present,
      pendingBoardCount: owner.pendingBoards.length,
      pendingBoards: owner.pendingBoards,
      pendingLightningCount: 0,
      pendingRoundCount: 0,
      operations: operations,
      movements: owner.movementEvidence,
      vtxoCompleteness: owner.inventoryCompleteness,
    );
  });
  @override
  Future<ArkQuote> estimate({
    required ArkSnapshot snapshot,
    required ArkQuoteRequest request,
    required String id,
    required Uri chainSource,
    required int configGeneration,
    required DateTime now,
  }) => stages.run('estimate', () async {
    if (request case ArkClaimQuoteRequest(:final ids)) {
      final claimable = owner.claimableIds;
      if (claimable != null && !ids.every(claimable.contains)) {
        throw const ArkBoundaryException(ArkValidationFailure());
      }
    }
    if (owner.requireBoardServerInfo && request is ArkBoardQuoteRequest) {
      owner.boardServerEvents.add('estimate-board');
      if (snapshot.serverInfo == null) {
        throw const ArkBoundaryException(ArkValidationFailure());
      }
    }
    final kind = switch (request) {
      ArkPaymentQuoteRequest() => ArkOperationKind.payment,
      ArkRenewalQuoteRequest() => ArkOperationKind.renewal,
      ArkEmergencyExitQuoteRequest() => ArkOperationKind.emergencyExit,
      ArkExitProgressQuoteRequest() => ArkOperationKind.exitProgress,
      ArkClaimQuoteRequest() => ArkOperationKind.claim,
      ArkBoardQuoteRequest() => ArkOperationKind.board,
    };
    final amount = switch (request) {
      ArkPaymentQuoteRequest(:final amount) => amount,
      ArkBoardQuoteRequest(:final amount) => amount,
      _ => Sats.fromInt(10000),
    };
    final destination = switch (request) {
      ArkPaymentQuoteRequest(:final destination) => destination.value,
      ArkEmergencyExitQuoteRequest(:final destination) => destination,
      ArkClaimQuoteRequest(:final destination) => destination,
      _ => null,
    };
    final selected = switch (request) {
      ArkRenewalQuoteRequest(:final ids) => ids,
      ArkEmergencyExitQuoteRequest(:final ids) => ids,
      ArkClaimQuoteRequest(:final ids) => ids,
      ArkBoardQuoteRequest() => const <String>[],
      _ => [FakeOpener.firstId],
    };
    final max = switch (request) {
      ArkEmergencyExitQuoteRequest(:final maxClaimFee) =>
        maxClaimFee ?? Sats.fromInt(20),
      ArkClaimQuoteRequest(:final maxFee) => maxFee,
      _ => null,
    };
    final estimatedFee = switch (kind) {
      ArkOperationKind.claim => owner.claimFee,
      ArkOperationKind.payment => owner.paymentFee,
      _ => 10,
    };
    final gross =
        amount.value +
        BigInt.from(switch (kind) {
          ArkOperationKind.payment => owner.paymentFee,
          ArkOperationKind.claim => 10000 * owner.claimReserveInputs.length,
          _ => 0,
        });
    final quote = ArkQuote(
      id: id,
      account: snapshot.account,
      generation: snapshot.revision,
      chainSource: chainSource,
      configGeneration: configGeneration,
      kind: kind,
      amount: Sats(gross),
      fee: Sats.fromInt(estimatedFee),
      net: Sats(gross - BigInt.from(estimatedFee)),
      selectedIds: selected,
      reserveOutpoints: kind == ArkOperationKind.claim
          ? owner.claimReserveInputs
          : const [],
      destination: destination,
      destinationKind: switch (request) {
        ArkPaymentQuoteRequest(:final destination) => destination.kind,
        _ => null,
      },
      observedTip: owner.tip,
      validUntil: now.add(const Duration(minutes: 2)),
      boardEvidence: switch ((request, owner.liveBoardTipHash)) {
        (ArkBoardQuoteRequest(), final hash?) => ArkBoardQuoteEvidence(
          serverKey: '02${'a' * 64}',
          tipHash: hash,
          requiredConfirmations: 2,
        ),
        _ => null,
      },
      maxClaimFee: max,
      feeRate: switch (request) {
        ArkEmergencyExitQuoteRequest(:final feeRate) => feeRate ?? FeeRate(2),
        ArkExitProgressQuoteRequest(:final feeRate) => feeRate ?? FeeRate(2),
        _ => null,
      },
    );
    owner.afterEstimate?.call();
    return quote;
  });
  @override
  Future<ArkOperation> execute(ArkQuote quote, String operationId) =>
      stages.run('execute', () async {
        owner.executes++;
        if (owner.failExecute) throw Exception('opaque native failure');
        return ArkOperation(
          id: operationId,
          kind: quote.kind,
          status: ArkOperationStatus.pending,
          chainSource: quote.chainSource,
          configGeneration: quote.configGeneration,
          nativeReference: '123',
          actualIds: quote.selectedIds,
        );
      });
  @override
  Future<List<String>> renewalCandidates() => stages.run(
    'renewal-candidates',
    () async => [FakeOpener.firstId, FakeOpener.secondId],
  );
  @override
  Future<List<ArkVtxo>> markScheduledRefreshes(List<ArkVtxo> vtxos) =>
      stages.run('scheduled-refreshes', () async {
        if (owner.failScheduledRefreshes) throw Exception('unreadable');
        return [
          for (final v in vtxos)
            v.withRefreshScheduled(owner.scheduledRefreshes.contains(v.id)),
        ];
      });
  @override
  Future<bool> payExitFee(String exitTxid, Uint8List child) =>
      stages.run('pay-exit-fee', () async {
        owner.paidExits.add(exitTxid);
        return true;
      });
  @override
  Future<ArkBoardFundingDetails> boardFunding() =>
      stages.run('funding', () async {
        owner.fundings++;
        if (this is ArkNativeLiveBoardSession) {
          return ArkBoardFundingDetails.scuttle(
            address: 'funding-address',
            token: 'opaque-funding-token',
            expiryHeight: owner.boardExpiry,
          );
        }
        return ArkBoardFundingDetails(
          address: 'funding-address',
          keypairIndex: 4,
          expiryHeight: owner.boardExpiry,
        );
      });
  @override
  Future<String> registerBoard(
    ArkRegisterBoard submission,
    ArkBoardFundingDetails funding,
  ) => stages.run('register', () async {
    owner.registrations++;
    return 'c' * 64;
  });
  @override
  Future<ArkClaimTransaction> prepareClaim(ArkQuote quote) => stages.run(
    'prepare-claim',
    () async {
      owner.preparations++;
      final prepare = owner.claimPreparer;
      if (prepare != null) {
        return prepare(quote);
      }
      return ArkClaimTransaction(
        rawTransaction: 'raw-public',
        signedPsbt: 'signed-public',
        actualIds: owner.claimActual,
        skippedIds: owner.claimSkipped,
        inputAmounts: {
          for (final id in [...owner.claimActual, ...owner.claimReserveInputs])
            id: '10000',
        },
        fee: owner.claimFee.toString(),
      );
    },
  );
  @override
  Future<ArkExitFees> advanceExits() => stages.run('advance-exits', () async {
    owner.advances++;
    return owner.exitFees;
  });
  @override
  Future<DateTime> nextRoundStart() =>
      stages.run('next-round', () async => DateTime.utc(2026, 11, 19, 12));
  @override
  Future<ArkReceiveDestination> receive(ArkReceiveRequest request) =>
      stages.run(
        'receive',
        () async => ArkReceiveDestination(
          kind: ArkDestinationKind.ark,
          value: 'address-${++owner.addresses}',
        ),
      );
  @override
  Future<ArkOperation?> reconcile(ArkOperation operation) =>
      stages.run('reconcile', () async {
        if (!owner.reconcileSuccess) return null;
        return ArkOperation(
          id: operation.id,
          kind: operation.kind,
          status: ArkOperationStatus.succeeded,
          chainSource: operation.chainSource,
          configGeneration: operation.configGeneration,
          nativeReference: operation.nativeReference,
          actualIds: operation.actualIds,
          skippedIds: operation.skippedIds,
          boardFunding: operation.boardFunding,
        );
      });
}

final class FakeLiveBoardSession extends FakeSession
    implements ArkNativeLiveBoardSession {
  FakeLiveBoardSession(super.owner, super.config, super.stages);
}

final class FakeOffboardSession extends FakeSession
    implements ArkNativeOffboardSession {
  FakeOffboardSession(super.owner, super.config, super.stages);
}

final class FakeExpiryPayoutSession extends FakeSession
    implements ArkNativeExpiryPayoutSession, ArkNativeIdentitySession {
  FakeExpiryPayoutSession(super.owner, super.config, super.stages);

  @override
  Future<ArkIdentity> identity() async => const ArkIdentity(
    arkAddress: 'tark1first',
    onchainDescriptor: "tr([00000000/86'/1'/1']tpub/0/*)",
  );

  @override
  Future<String> signMessage(String message) async => 'signed:$message';

  @override
  Future<bool> hasPaidExpiryPayout() async => owner.paidPayout;

  @override
  Future<String?> expiryPayoutAddress() async => owner.payoutAddress;

  @override
  Future<ArkExpiryPayoutSweep?> prepareExpiryPayoutSweep(
    List<String> outpoints,
    String destination,
  ) async => owner.payoutSweep?.call(outpoints, destination);
}

final class FakeVerifier implements ArkTransactionVerifierPort {
  bool finalised = false;
  bool wrongInputs = false;

  /// The VTXOs a verified claim spends, 10,000 sats each.
  List<String> claimInputs = [FakeOpener.firstId];
  int fee = 10;
  @override
  Future<Result<ArkBoardPsbtFacts, ArkWalletFailure>> inspectBoardPsbt({
    required String unfinalisedPsbt,
    required BitcoinNetwork network,
  }) async => Ok(
    ArkBoardPsbtFacts(
      unsignedTxid: 'c' * 64,
      finalised: finalised,
      nativeSegwitInputs: true,
      outputs: [
        ArkTransactionOutput(
          scriptPubkey: 'script',
          address: 'funding-address',
          amount: Sats.fromInt(1000),
        ),
      ],
    ),
  );
  @override
  Future<Result<ArkTransactionFacts, ArkWalletFailure>> inspectTransaction({
    required String transactionHex,
    required String signedPsbt,
    required BitcoinNetwork network,
  }) async => Ok(
    ArkTransactionFacts(
      txid: 'd' * 64,
      psbtTxid: 'd' * 64,
      inputs: [
        for (final id in wrongInputs ? [FakeOpener.secondId] : claimInputs)
          ArkTransactionInput(
            outpoint: id,
            amount: Sats.fromInt(10000),
            finalWitness: true,
          ),
      ],
      outputs: [
        ArkTransactionOutput(
          scriptPubkey: 'script',
          address: 'destination',
          amount: Sats.fromInt(10000 * claimInputs.length - fee),
        ),
      ],
      fee: Sats.fromInt(fee),
    ),
  );
}

/// Counts the claims it is handed; sends nothing.
final class FakeClaimDelivery implements HttpArkClaimDelivery {
  final FakeOpener native;
  FakeClaimDelivery(this.native);
  @override
  Duration get deadline => const Duration(seconds: 15);
  @override
  Future<void> post(Uri source, String raw, String expectedTxid) async {
    native.broadcasts++;
  }
}
