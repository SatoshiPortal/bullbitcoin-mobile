import 'package:flutter/widgets.dart' show TextStyle, Widget;
import 'package:swaps/src/widgets/swap_mnemonic_view.dart';
import 'package:meta/meta.dart' show visibleForTesting;

import 'dart:async';
import 'dart:convert';

import 'package:swaps/src/util.dart';
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/domain/boltz_swaps.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/swap_resolver.dart';
import 'package:primitives/primitives.dart'
    show Err, Network, NetworkPersistenceCode, Ok, Result, NetworkEnv;
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/data/models/swap_network.dart';
import 'package:swaps/src/domain/entities/derived_swap_master_key.dart';
import 'package:swaps/src/domain/entities/restored_swap.dart';
import 'package:swaps/src/domain/entities/pending_claim.dart';
import 'package:swaps/src/domain/entities/zero_conf_policy.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/domain/entities/swap_master_key_info.dart';
import 'package:swaps/src/domain/entities/swap_server.dart';
import 'package:swaps/src/domain/entities/swap_server_connection.dart';
import 'package:swaps/src/domain/entities/swap_tx_outspend.dart'
    hide SwapDirection;
import 'package:swaps/src/domain/entities/swap_tx_outspend.dart' as outspend;
import 'package:swaps/src/log.dart';
import 'package:swaps/src/swap_diagnostic_category.dart';
import 'package:rust_bindings/boltz.dart' as boltz;

/// Fresh receive address on [walletId], for claim/refund destinations.
typedef NewAddressFor = Future<Result<String, SwapsFailure>> Function(
  String walletId,
);

/// Look up one wallet transaction (null when absent) from the wallet's
/// current view — the caller is responsible for any freshening it needs
/// (app-level syncs converge; the outspend recovery reads whatever the
/// wallet knows at that moment and fails closed on absence).
typedef WalletTxLookup = Future<SwapWalletTx?> Function(
  String txid, {
  required String walletId,
});

/// All of a wallet's transactions. [sync] freshens the wallet first.
/// A null result means the read or requested refresh was unavailable.
typedef WalletTxsLookup = Future<List<SwapWalletTx>?> Function(
  String walletId, {
  bool sync,
});

/// Fastest-confirmation absolute fee for [txSize] vbytes; throws when the
/// estimate is unavailable (the engine falls back to the relay floor).
typedef FastestFee = Future<int> Function({
  required int txSize,
  required bool isLiquid,
  required NetworkEnv environment,
});

/// The user's zero-conf choice for this engine's environment.
typedef ZeroConfReader = Future<ZeroConfPolicy> Function();

typedef WalletsList = Future<List<SwapWalletInfo>> Function({
  required NetworkEnv environment,
});

/// The swap master key derived from the default bitcoin wallet by the app's
/// secrets layer; null when unavailable (watch-only / hardware-only /
/// pre-onboarding). Only invoked when no key is stored yet.
typedef SwapMasterKeySource = Future<DerivedSwapMasterKey?> Function({
  required NetworkEnv environment,
});

class BoltzSwapRepository implements SwapResolver, BoltzSwaps {
  final BoltzDatasource _boltz;
  final NetworkEnv _environment;
  final ElectrumRunner _electrum;
  final NewAddressFor _newAddressFor;
  final WalletTxLookup _walletTx;
  final WalletTxsLookup _walletTxs;
  final Set<String> _lateCoopSignTried = {};
  final FastestFee _fastestFee;
  final WalletsList _wallets;
  final SwapMasterKeySource _swapMasterKeySource;
  final LockupChain _lockupChain;
  final ZeroConfReader _zeroConf;

  /// Serializes swap creation so two concurrent creations can never compute
  /// the same key index from a stale table scan.
  Future<void> _creationLock = Future.value();
  bool _effectsSuspended = false;

  @override
  void suspendEffects() => _effectsSuspended = true;

  @override
  void resumeEffects() => _effectsSuspended = false;

  void _requireEffectAdmission() {
    if (_effectsSuspended) throw const SwapsBusyFailure();
  }

  BoltzSwapRepository({
    required this._boltz,
    required this._environment,
    required this._electrum,
    required this._newAddressFor,
    required this._walletTx,
    required this._walletTxs,
    required this._fastestFee,
    required this._wallets,
    required this._swapMasterKeySource,
    required this._lockupChain,
    required this._zeroConf,
  }) {
    if (_boltz.environment != _environment) {
      throw ArgumentError('Swap engine and storage network differ');
    }
    _boltz.effectAdmission = _requireEffectAdmission;
    _boltz.zeroConf = _zeroConf;
  }

  /// The chain-qualified network of one side of this environment. The swap id
  /// alone is never a storage identity: the same provider id can exist on
  /// Bitcoin and Liquid.
  Network _network({required bool isLiquid}) =>
      swapNetwork(_environment, isLiquid: isLiquid);

  Set<Network> get _networks => {
    _network(isLiquid: false),
    _network(isLiquid: true),
  };

  /// Looks a swap up across the two networks of this environment. Generic
  /// by-id entry points must name their environment; the returned model
  /// carries the network that actually held the row.
  Future<SwapModel?> _fetchModel(String swapId) =>
      _boltz.storage.fetchUnique(_networks, swapId);

  /// Serializes a by-id write across both candidate networks of this
  /// environment. The id alone never names a chain, and taking the lock from a
  /// row read outside the critical section would let a row created in that
  /// window be written under the other chain's lock.
  Future<T> _mutate<T>(String swapId, Future<T> Function() write) =>
      _boltz.storage.mutateAny(_networks, swapId, write);

  /// The Boltz provider on the backend at [url], over the shared [storage].
  factory BoltzSwapRepository.connect({
    required String url,
    SwapServerCredentials? credentials,
    String? webSocketUrl,
    String? bitcoinExplorerUrl,
    String? liquidExplorerUrl,
    required SwapStorage storage,
    required NetworkEnv environment,
    required ElectrumRunner electrum,
    required LockupChain lockupChain,
    required NewAddressFor newAddressFor,
    required WalletTxLookup walletTx,
    required WalletTxsLookup walletTxs,
    required FastestFee fastestFee,
    required WalletsList wallets,
    required SwapMasterKeySource swapMasterKeySource,
    required ZeroConfReader zeroConf,
  }) => BoltzSwapRepository(
    boltz: BoltzDatasource(
      url: url,
      credentials: credentials,
      environment: environment,
      webSocketUrl: webSocketUrl,
      bitcoinExplorerUrl: bitcoinExplorerUrl,
      liquidExplorerUrl: liquidExplorerUrl,
      boltzStore: storage,
    ),
    environment: environment,
    electrum: electrum,
    lockupChain: lockupChain,
    newAddressFor: newAddressFor,
    walletTx: walletTx,
    walletTxs: walletTxs,
    fastestFee: fastestFee,
    wallets: wallets,
    swapMasterKeySource: swapMasterKeySource,
    zeroConf: zeroConf,
  );

  /// Closes the backend connection; the provider is unusable afterwards.
  void dispose() => _boltz.dispose();

  /// Joins provider event writes, not native creations already admitted here.
  Future<void> close() => _boltz.close();

  Future<T> _withCreationLock<T>(Future<T> Function() action) {
    final completer = Completer<void>();
    final previous = _creationLock;
    _creationLock = completer.future;
    return previous
        .catchError((_) {})
        .then((_) => action())
        .whenComplete(completer.complete);
  }

  /// Runs one engine creation call. The engine keeps the phase a failure came
  /// from: a preflight cause keeps its original meaning, a refusal stands, and
  /// only an explicit creation-request outage may be read as Boltz being
  /// unavailable. Anything else proves nothing about the swap Boltz may hold —
  /// including a raw transport or server error the engine left unclassified,
  /// which is never a [SwapsBoltzUnavailableFailure] the exchange fallback may
  /// act on.
  Future<T> _acceptedCreation<T>(Future<T> Function() create) async {
    try {
      return await create();
    } catch (e, stackTrace) {
      if (e is Error) rethrow;
      if (e is SwapCreationPreflightException) {
        Error.throwWithStackTrace(e.cause, stackTrace);
      }
      if (e is SwapCreationUnavailableException ||
          e is SwapCreationUnconfirmedException ||
          isSwapCreationRefusal(e)) {
        rethrow;
      }
      Error.throwWithStackTrace(
        SwapCreationUnconfirmedException(_errorMessage(e)),
        stackTrace,
      );
    }
  }

  Stream<Swap> get swapUpdatesStream =>
      _boltz.swapUpdatesStream.map((swapModel) => swapModel.toEntity());

  /// RECEIVE LN TO BTC

  Future<LnReceiveSwap> _boltzCreateLightningToBitcoinSwap({
    required String walletId,
    required int amountSat,
    required ElectrumConnection electrum,
    required String claimAddress,
    String? description,
  }) async {
    return _withCreationLock(() async {
      final index = await _reserveSwapKeyIndex(1);
      final btcLnSwap = await _acceptedCreation(
        () => _boltz.createBtcReverseSwap(
          walletId: walletId,
          index: index,
          outAmount: amountSat,
          environment: _environment,
          electrum: electrum,
          magicRouteHintAddress: claimAddress,
          description: description,
        ),
      );
      return btcLnSwap.toEntity() as LnReceiveSwap;
    });
  }

  /// Signs the claim; the datasource stores it before it is returned.
  Future<PendingClaim> _claimLightningToBitcoinSwap({
    required String swapId,
    required String bitcoinAddress,
    required boltz.TxFee fee,
    bool cooperate = true,
    required bool acceptZeroConf,
    ElectrumConnection? electrum,
  }) async {
    _requireEffectAdmission();
    return _boltz.claimBtcReverseSwap(
      swapId: swapId,
      claimAddress: bitcoinAddress,
      fee: fee,
      tryCooperate: cooperate,
      acceptZeroConf: acceptZeroConf,
      electrum: electrum,
    );
  }

  /// RECEIVE LN TO LBTC

  Future<LnReceiveSwap> _boltzCreateLightningToLiquidSwap({
    required String walletId,
    required int amountSat,
    required ElectrumConnection electrum,
    required String claimAddress,
    String? description,
  }) async {
    return _withCreationLock(() async {
      final index = await _reserveSwapKeyIndex(1);
      final lbtcLnSwap = await _acceptedCreation(
        () => _boltz.createLBtcReverseSwap(
          walletId: walletId,
          index: index,
          outAmount: amountSat,
          environment: _environment,
          electrum: electrum,
          magicRouteHintAddress: claimAddress,
          description: description,
        ),
      );

      return lbtcLnSwap.toEntity() as LnReceiveSwap;
    });
  }

  /// Signs the claim; the datasource stores it before it is returned.
  Future<PendingClaim> _claimLightningToLiquidSwap({
    required String swapId,
    required String liquidAddress,
    required boltz.TxFee fee,
    bool cooperate = true,
    required bool acceptZeroConf,
    ElectrumConnection? electrum,
  }) async {
    _requireEffectAdmission();
    return _boltz.claimLBtcReverseSwap(
      swapId: swapId,
      claimAddress: liquidAddress,
      fee: fee,
      tryCooperate: cooperate,
      acceptZeroConf: acceptZeroConf,
      electrum: electrum,
    );
  }

  /// SEND BTC TO LN

  Future<LnSendSwap> _boltzCreateBitcoinToLightningSwap({
    required String walletId,
    required String invoice,
    required ElectrumConnection electrum,
  }) async {
    return _withCreationLock(() async {
      final index = await _reserveSwapKeyIndex(1);
      final btcLnSwap = await _acceptedCreation(
        () => _boltz.createBtcSubmarineSwap(
          walletId: walletId,
          index: index,
          invoice: invoice,
          environment: _environment,
          electrum: electrum,
        ),
      );

      return btcLnSwap.toEntity() as LnSendSwap;
    });
  }

  Future<void> coopSignBitcoinToLightningSwap({required String swapId}) async {
    _requireEffectAdmission();
    await _boltz.coopSignBtcSubmarineSwap(swapId: swapId);
    await _updateCompletedSendSwap(swapId: swapId);
    return;
  }

  Future<String> refundBitcoinToLightningSwap({
    required String swapId,
    required String bitcoinAddress,
    required int absoluteFees,
    bool cooperate = true,
    ElectrumConnection? electrum,
  }) async {
    _requireEffectAdmission();
    final signedTxHex = await _boltz.refundBtcSubmarineSwap(
      swapId: swapId,
      refundAddress: bitcoinAddress,
      absoluteFees: absoluteFees,
      tryCooperate: cooperate,
      electrum: electrum,
    );

    return await _boltz.broadcastBtcLnSwap(
      swapId: swapId,
      signedTxHex: signedTxHex,
      broadcastViaBoltz: false,
      electrum: electrum,
    );
  }

  /// SEND LBTC TO LN

  Future<LnSendSwap> _boltzCreateLiquidToLightningSwap({
    required String walletId,
    required String invoice,
    required ElectrumConnection electrum,
  }) async {
    return _withCreationLock(() async {
      final index = await _reserveSwapKeyIndex(1);
      final lbtcLnSwap = await _acceptedCreation(
        () => _boltz.createLbtcSubmarineSwap(
          walletId: walletId,
          index: index,
          invoice: invoice,
          environment: _environment,
          electrum: electrum,
        ),
      );

      return lbtcLnSwap.toEntity() as LnSendSwap;
    });
  }

  Future<void> coopSignLiquidToLightningSwap({required String swapId}) async {
    _requireEffectAdmission();
    await _boltz.coopSignLbtcSubmarineSwap(swapId: swapId);
    await _updateCompletedSendSwap(swapId: swapId);
    return;
  }

  Future<String> refundLiquidToLightningSwap({
    required String swapId,
    required String liquidAddress,
    required int absoluteFees,
    bool cooperate = true,
    ElectrumConnection? electrum,
  }) async {
    _requireEffectAdmission();
    final signedTxHex = await _boltz.refundLbtcSubmarineSwap(
      swapId: swapId,
      refundAddress: liquidAddress,
      absoluteFees: absoluteFees,
      tryCooperate: cooperate,
      electrum: electrum,
    );

    return await _boltz.broadcastLbtcLnSwap(
      swapId: swapId,
      signedTxHex: signedTxHex,
      broadcastViaBoltz: false,
      electrum: electrum,
    );
  }

  Future<ChainSwap> _boltzCreateBitcoinToLiquidSwap({
    required String sendWalletId,
    required int amountSat,
    required ElectrumConnection btcElectrum,
    required ElectrumConnection lbtcElectrum,
    String? receiveWalletId,
    String? externalRecipientAddress,
  }) async {
    return _withCreationLock(() async {
      final index = await _reserveSwapKeyIndex(2);
      final chainSwap = await _acceptedCreation(
        () => _boltz.createBtcToLbtcChainSwap(
          sendWalletId: sendWalletId,
          index: index,
          amountSat: amountSat,
          environment: _environment,
          btcElectrum: btcElectrum,
          lbtcElectrum: lbtcElectrum,
          receiveWalletId: receiveWalletId,
          externalRecipientAddress: externalRecipientAddress,
        ),
      );

      return chainSwap.toEntity() as ChainSwap;
    });
  }

  Future<ChainSwap> _boltzCreateLiquidToBitcoinSwap({
    required String sendWalletId,
    required int amountSat,
    required ElectrumConnection btcElectrum,
    required ElectrumConnection lbtcElectrum,
    String? receiveWalletId,
    String? externalRecipientAddress,
  }) async {
    return _withCreationLock(() async {
      final index = await _reserveSwapKeyIndex(2);
      final chainSwap = await _acceptedCreation(
        () => _boltz.createLbtcToBtcChainSwap(
          sendWalletId: sendWalletId,
          index: index,
          amountSat: amountSat,
          environment: _environment,
          btcElectrum: btcElectrum,
          lbtcElectrum: lbtcElectrum,
          receiveWalletId: receiveWalletId,
          externalRecipientAddress: externalRecipientAddress,
        ),
      );

      return chainSwap.toEntity() as ChainSwap;
    });
  }

  /// Signs the claim; the datasource stores it before it is returned.
  Future<PendingClaim> _claimLiquidToBitcoinSwap({
    required String swapId,
    required String bitcoinClaimAddress,
    required boltz.TxFee fee,
    bool cooperate = true,
    required bool acceptZeroConf,
    ElectrumConnection? electrum,
  }) async {
    _requireEffectAdmission();
    return _boltz.claimLbtcToBtcChainSwap(
      swapId: swapId,
      claimBitcoinAddress: bitcoinClaimAddress,
      fee: fee,
      tryCooperate: cooperate,
      acceptZeroConf: acceptZeroConf,
      counterpartyElectrum: await _electrumConnection(isLiquid: true),
      electrum: electrum,
    );
  }

  /// Signs the claim; the datasource stores it before it is returned.
  Future<PendingClaim> _claimBitcoinToLiquidSwap({
    required String swapId,
    required String liquidClaimAddress,
    required boltz.TxFee fee,
    bool cooperate = true,
    required bool acceptZeroConf,
    ElectrumConnection? electrum,
  }) async {
    _requireEffectAdmission();
    return _boltz.claimBtcToLbtcChainSwap(
      swapId: swapId,
      claimLiquidAddress: liquidClaimAddress,
      fee: fee,
      tryCooperate: cooperate,
      acceptZeroConf: acceptZeroConf,
      counterpartyElectrum: await _electrumConnection(isLiquid: false),
      electrum: electrum,
    );
  }

  Future<String> refundBitcoinToLiquidSwap({
    required String swapId,
    required String bitcoinRefundAddress,
    required int absoluteFees,
    bool cooperate = true,
    ElectrumConnection? electrum,
  }) async {
    _requireEffectAdmission();
    final signedTxHex = await _boltz.refundBtcToLbtcChainSwap(
      swapId: swapId,
      refundBitcoinAddress: bitcoinRefundAddress,
      absoluteFees: absoluteFees,
      tryCooperate: cooperate,
      counterpartyElectrum: await _electrumConnection(isLiquid: true),
      electrum: electrum,
    );

    return await _boltz.broadcastChainSwapRefund(
      swapId: swapId,
      signedTxHex: signedTxHex,
      broadcastViaBoltz: false,
      electrum: electrum,
    );
  }

  Future<String> refundLiquidToBitcoinSwap({
    required String swapId,
    required String liquidRefundAddress,
    required int absoluteFees,
    bool cooperate = true,
    ElectrumConnection? electrum,
  }) async {
    _requireEffectAdmission();
    final signedTxHex = await _boltz.refundLbtcToBtcChainSwap(
      swapId: swapId,
      refundLiquidAddress: liquidRefundAddress,
      absoluteFees: absoluteFees,
      tryCooperate: cooperate,
      counterpartyElectrum: await _electrumConnection(isLiquid: false),
      electrum: electrum,
    );

    return await _boltz.broadcastChainSwapRefund(
      swapId: swapId,
      signedTxHex: signedTxHex,
      broadcastViaBoltz: false,
      electrum: electrum,
    );
  }

  // STORAGE

  Future<Swap> getSwap({required String swapId}) async {
    final swapModel = await _fetchModel(swapId);
    if (swapModel == null) {
      throw "No swap found";
    }
    return swapModel.toEntity();
  }

  /// DB-backed: emits current state on listen + every change, so observers
  /// can't miss a terminal update like the old broadcast stream could.
  Stream<Swap> watchSwap({required String swapId}) => _boltz.storage
      .watchAny(_networks, swapId)
      .map((model) => model.toEntity());

  Future<Swap> reconcileLockupTxid(Swap swap) async {
    // Only a chain swap missing its lockup txid needs this. Submarine
    // lockups are recorded at broadcast the same way; a reverse swap has no
    // user lockup.
    if (swap is! ChainSwap || swap.sendTxid != null) return swap;
    try {
      // Derived from our own swap secrets (Boltz-free); returns null when no
      // lockup is on chain yet (e.g. a swap created but never funded), which
      // self-gates this to genuinely-broadcast-but-unrecorded swaps.
      final swapObject = await _boltz.fetchChainSwap(swap.network, swap.id);
      final lockupTxid = await _boltz.chainSwapUserLockupTxid(swapObject);
      if (lockupTxid == null) return swap;
      swapsLog.fine(
        'SWAPS: lockup txid recovered from chain (crash-window backfill)',
      );
      // Reuses updatePaidSendSwap: it records sendTxid and only promotes
      // pending->paid, so an already-expired/failed row keeps its status
      // while gaining the sendTxid the refund path requires.
      await updatePaidSendSwap(swapId: swap.id, txid: lockupTxid);
      return await getSwap(swapId: swap.id);
    } catch (e) {
      swapsLog.warning(
        'SWAPS: lockup-txid backfill skipped op=lockup_backfill '
        'category=${swapDiagnosticCategory(e)}',
      );
      return swap;
    }
  }

  Future<void> updatePaidSendSwap({
    required String swapId,
    required String txid,
    int? absoluteFees,
  }) => _mutate(swapId, () async {
    final swapModel = await _fetchModel(swapId);
    if (swapModel == null) {
      throw "No swap model found";
    }

    final swap = swapModel.toEntity();
    // check the status before updating it
    // it is possible that the stream updates the status before this method
    // we don't want a status ahead of paid to be updated back to paid
    // Boltz honours only the first transaction to a lockup address, so the
    // first recorded lockup is never replaced by a later one.
    final recorded = switch (swap) {
      LnSendSwap(:final sendTxid) || ChainSwap(:final sendTxid) => sendTxid,
      LnReceiveSwap() => null,
    };
    if (recorded != null && recorded != txid) {
      swapsLog.warning('SWAPS: lockup already recorded; ignoring duplicate');
    }
    final lockupTxid = recorded ?? txid;
    final updatedSwap = switch (swap) {
      LnSendSwap() => swap.copyWith(
        sendTxid: lockupTxid,
        pendingLockupTx: null,
        pendingLockupTxid: null,
        status: swap.status == SwapStatus.pending
            ? SwapStatus.paid
            : swap.status,
        fees: absoluteFees != null
            ? swap.fees?.copyWith(lockupFee: absoluteFees)
            : swap.fees,
      ),
      ChainSwap() => swap.copyWith(
        sendTxid: lockupTxid,
        pendingLockupTx: null,
        pendingLockupTxid: null,
        status: swap.status == SwapStatus.pending
            ? SwapStatus.paid
            : swap.status,
        fees: absoluteFees != null
            ? swap.fees?.copyWith(lockupFee: absoluteFees)
            : swap.fees,
      ),
      _ => throw "Only lnSend or chain swaps can be marked as paid",
    };

    await _boltz.storage.store(SwapModel.fromEntity(updatedSwap));
  });

  Future<Swap> _recordPendingLockup({
    required String swapId,
    required String signedTx,
  }) => _mutate(swapId, () async {
    final model = await _fetchModel(swapId);
    if (model == null) throw SwapsException('swap $swapId not found');
    final swap = model.toEntity();
    final (lockup, pending) = switch (swap) {
      LnSendSwap(:final sendTxid, :final pendingLockupTx) ||
      ChainSwap(
        :final sendTxid,
        :final pendingLockupTx,
      ) => (sendTxid, pendingLockupTx),
      LnReceiveSwap() => throw SwapsException(
        'reverse swap $swapId has no lockup of ours',
      ),
    };
    if (lockup != null) {
      throw SwapsException('swap $swapId already records a lockup');
    }
    if (pending == signedTx) return swap;
    if (pending != null) {
      throw SwapsException('swap $swapId already has a lockup being confirmed');
    }
    final txid = await _lockupChain.txidOf(
      signedTx: signedTx,
      isLiquid: switch (swap) {
        LnSendSwap() => swap.type == SwapType.liquidToLightning,
        ChainSwap() => swap.type == SwapType.liquidToBitcoin,
        LnReceiveSwap() => false,
      },
    );
    final updated = switch (swap) {
      LnSendSwap() => swap.copyWith(
        pendingLockupTx: signedTx,
        pendingLockupTxid: txid,
      ),
      ChainSwap() => swap.copyWith(
        pendingLockupTx: signedTx,
        pendingLockupTxid: txid,
      ),
      LnReceiveSwap() => swap,
    };
    await _boltz.storage.store(SwapModel.fromEntity(updated));
    return updated;
  });

  Future<void> _dropPendingLockup(String swapId) => _mutate(swapId, () async {
    final model = await _fetchModel(swapId);
    if (model == null) return;
    final updated = switch (model.toEntity()) {
      final LnSendSwap swap => swap.copyWith(
        pendingLockupTx: null,
        pendingLockupTxid: null,
      ),
      final ChainSwap swap => swap.copyWith(
        pendingLockupTx: null,
        pendingLockupTxid: null,
      ),
      final LnReceiveSwap swap => swap,
    };
    await _boltz.storage.store(SwapModel.fromEntity(updated));
  });

  /// Settles a lockup whose broadcast outcome is unknown, from the user's own
  /// servers: a known txid is recorded; otherwise the identical signed
  /// transaction is rebroadcast, which can never create a second lockup. A
  /// swap that already failed is never funded fresh once the lookup proves
  /// the lockup never went out; without a locally computed txid it is
  /// rebroadcast anyway — either it was out already, or the refund returns
  /// it. Boltz's own status events record the lockup too (see
  /// [SwapStatusMapper]).
  Future<Swap> resolvePendingLockup(Swap swap) async {
    final (pendingTx, pendingTxid, lockupTxid, isLiquid) = switch (swap) {
      LnSendSwap(
        :final pendingLockupTx,
        :final pendingLockupTxid,
        :final sendTxid,
      ) =>
        (
          pendingLockupTx,
          pendingLockupTxid,
          sendTxid,
          swap.type == SwapType.liquidToLightning,
        ),
      ChainSwap(
        :final pendingLockupTx,
        :final pendingLockupTxid,
        :final sendTxid,
      ) =>
        (
          pendingLockupTx,
          pendingLockupTxid,
          sendTxid,
          swap.type == SwapType.liquidToBitcoin,
        ),
      LnReceiveSwap() => (null, null, null, false),
    };
    if (pendingTx == null || lockupTxid != null) return swap;
    try {
      Future<bool> known(String txid) => _lockupChain.isKnown(
        txid: txid,
        signedTx: pendingTx,
        isLiquid: isLiquid,
        environment: _environment,
      );

      Future<Swap> record(String txid) async {
        await updatePaidSendSwap(swapId: swap.id, txid: txid);
        swapsLog.fine('SWAPS: pending lockup confirmed');
        return getSwap(swapId: swap.id);
      }

      Future<Swap> drop(String reason) async {
        await _dropPendingLockup(swap.id);
        swapsLog.fine('SWAPS: pending lockup dropped ($reason)');
        return getSwap(swapId: swap.id);
      }

      if (pendingTxid != null) {
        if (await known(pendingTxid)) return await record(pendingTxid);
        // The txid is computed from our own signed lockup: unknown means it
        // never went out, and a swap that already failed is not funded
        // fresh.
        if (swap.status.hasFailed) {
          return await drop('never broadcast; swap ${swap.status.name}');
        }
      }

      _requireEffectAdmission();
      switch (await _lockupChain.broadcast(
        requireAdmission: _requireEffectAdmission,
        signedTx: pendingTx,
        isLiquid: isLiquid,
        environment: _environment,
      )) {
        case LockupAccepted(:final txid):
          return await record(txid);
        case LockupAlreadyInChain():
          if (pendingTxid != null && await known(pendingTxid)) {
            return await record(pendingTxid);
          }
          return swap;
        case LockupRejected():
          if (pendingTxid != null && await known(pendingTxid)) {
            return await record(pendingTxid);
          }
          return await drop('rejected by the node');
        case LockupOutcomeUnknown():
          return swap;
      }
    } catch (e) {
      if (e is SwapsBusyFailure || e is SwapsAuthorizationFailure) rethrow;
      swapsLog.warning(
        'SWAPS: pending lockup not settled op=lockup_settlement '
        'category=${swapDiagnosticCategory(e)}',
      );
      return swap;
    }
  }

  /// PRIVATE
  Future<void> _updateCompletedSendSwap({required String swapId}) =>
      _mutate(swapId, () async {
        final swapModel = await _fetchModel(swapId);
        if (swapModel == null) {
          throw "No swap model found";
        }

        final swap = swapModel.toEntity();
        if (swap.status == SwapStatus.completed) return;
        if (!(swap.status == SwapStatus.paid ||
            swap.status == SwapStatus.canCoop)) {
          throw "Can only update status of a paid or canCoop swap";
        }

        // Handle each type separately
        final updatedSwap = switch (swap) {
          LnReceiveSwap() =>
            swap.receiveTxid != null
                ? swap.copyWith(
                    completionTime: DateTime.now(),
                    status: SwapStatus.completed,
                  )
                : swap,
          LnSendSwap() => swap.copyWith(
            completionTime: DateTime.now(),
            status: SwapStatus.completed,
          ),
          ChainSwap() =>
            (swap.receiveTxid != null || swap.refundTxid != null)
                ? swap.copyWith(
                    completionTime: DateTime.now(),
                    status: SwapStatus.completed,
                  )
                : swap,
        };

        await _boltz.storage.store(SwapModel.fromEntity(updatedSwap));
      });

  /// Binds the swap master key to [walletFingerprint] for reads and reports
  /// whether it already exists — cheap, so the caller can skip decrypting the
  /// wallet seed when the key is already present.
  Future<bool> swapMasterKeyReady({required String walletFingerprint}) =>
      _boltz.swapMasterKeyReady(
        walletFingerprint: walletFingerprint,
        environment: _environment,
      );

  /// Persists a swap master key the app's secrets layer derived. Called once,
  /// only when [swapMasterKeyReady] reported a miss, so swap creation and
  /// restore READ the key from storage and never derive lazily.
  Future<void> storeSwapMasterKey(DerivedSwapMasterKey key) =>
      _boltz.storeSwapMasterKey(key: key, environment: _environment);

  /// What the seed viewer shows about the swap master key for
  /// [walletFingerprint]; null when none is stored. Carries no words — see
  /// the sealed recovery widget.
  Future<SwapMasterKeyInfo?> getSwapMasterKeyInfo({
    required String walletFingerprint,
  }) async {
    final model = await _boltz.getSwapMasterKeyForWallet(
      walletFingerprint: walletFingerprint,
      environment: _environment,
    );
    if (model == null) return null;
    return SwapMasterKeyInfo(
      fingerprint: model.fingerprint,
      walletFingerprint: walletFingerprint,
      network: model.network,
    );
  }

  // Reverse and submarine swaps consume 1 index; chain swaps consume 2 (boltz
  // derives the refund key at `index` and the claim key at `index + 1`).
  Future<int> _reserveSwapKeyIndex(int count) async {
    final swapMasterKey = await _boltz.getSwapMasterKey(
      environment: _environment,
    );
    // The index counter is keyed by the swap master key's OWN fingerprint —
    // NOT the default wallet's fingerprint (which keys the master key blob).
    // Both are 1:1 with the seed, so they stay consistent.
    final stored = await _boltz.storage.getSwapKeyIndex(
      swapMasterKey.fingerprint,
    );
    // Local collision floor, re-checked on EVERY reservation: a rescue
    // imports swaps at their original indices without advancing this
    // counter, so the counter alone can lag behind a rescued swap and hand
    // out an in-use index (the keyIndex-reuse bug). Only rescued swaps
    // count: swaps from before 6.12 were derived from the wallet seed, not
    // this key, and their indices would push new swaps past the range
    // Boltz's gap-limited restore scans. Chain swaps occupy two indices.
    var localHighest = -1;
    for (final row in await _allStoredRows()) {
      if (!row.recovered) continue;
      final top = row is ChainSwapModel ? row.keyIndex + 1 : row.keyIndex;
      if (top > localHighest) localHighest = top;
    }
    final int seedFloor;
    if (stored == null) {
      // Also seed past every index Boltz has a swap for, so a new swap
      // can't re-derive an in-use key on a recovered seed. Boltz's restore
      // endpoint is gap-limited and can under-report, hence the local floor
      // above still applies.
      seedFloor = await _boltz.nextSwapIndex(swapMasterKey: swapMasterKey);
    } else {
      seedFloor = stored;
    }
    final floor = seedFloor > localHighest + 1 ? seedFloor : localHighest + 1;
    final current = await _boltz.storage.reserveSwapKeyIndex(
      swapMasterKey.fingerprint,
      count,
      floor,
    );
    swapsLog.fine('SWAP_KEY: reserved index count=$count');
    return current;
  }

  /// Single write path for the watcher: re-fetches the stored swap and
  /// merges only the given fields, so a concurrent write (preimage, lockup
  /// fees, sendTxid) is never clobbered by a stale in-memory copy.
  Future<Swap> updateSwapFields(
    String swapId, {
    SwapStatus? status,
    String? receiveTxid,
    String? refundTxid,
    String? receiveAddress,
    String? refundAddress,
    String? preimage,
    int? claimFee,
    int? refundFee,
    DateTime? completionTime,
    // Null means "keep" for every field above, so retracting a recorded
    // claim/refund tx (un-wedging a mis-settled swap) needs an explicit flag.
    bool clearReceiveTxid = false,
    bool clearRefundTxid = false,
    bool clearPendingClaim = false,
  }) => _mutate(swapId, () async {
    final swapModel = await _fetchModel(swapId);
    if (swapModel == null) {
      throw 'No swap model found';
    }
    final swap = swapModel.toEntity();
    final fees = (swap.fees ?? const SwapFees()).copyWith(
      claimFee: claimFee ?? swap.fees?.claimFee,
      refundFee: refundFee ?? swap.fees?.refundFee,
    );

    final updated = switch (swap) {
      LnReceiveSwap() => swap.copyWith(
        status: status ?? swap.status,
        receiveTxid: clearReceiveTxid ? null : receiveTxid ?? swap.receiveTxid,
        pendingClaim: receiveTxid == null && !clearPendingClaim
            ? swap.pendingClaim
            : null,
        receiveAddress: receiveAddress ?? swap.receiveAddress,
        completionTime: completionTime ?? swap.completionTime,
        fees: fees,
      ),
      LnSendSwap() => swap.copyWith(
        status: status ?? swap.status,
        refundTxid: clearRefundTxid ? null : refundTxid ?? swap.refundTxid,
        refundAddress: refundAddress ?? swap.refundAddress,
        preimage: preimage ?? swap.preimage,
        completionTime: completionTime ?? swap.completionTime,
        fees: fees,
      ),
      ChainSwap() => swap.copyWith(
        status: status ?? swap.status,
        receiveTxid: clearReceiveTxid ? null : receiveTxid ?? swap.receiveTxid,
        pendingClaim:
            receiveTxid == null && refundTxid == null && !clearPendingClaim
            ? swap.pendingClaim
            : null,
        refundTxid: clearRefundTxid ? null : refundTxid ?? swap.refundTxid,
        receiveAddress: receiveAddress ?? swap.receiveAddress,
        refundAddress: refundAddress ?? swap.refundAddress,
        completionTime: completionTime ?? swap.completionTime,
        fees: fees,
      ),
    };

    swapsLog.fine(
      '[SwapStore] update'
      '${status != null ? ' status=${swap.status.name}->${status.name}' : ''}'
      '${receiveTxid != null ? ' receiveTxid=set' : ''}'
      '${clearReceiveTxid ? ' receiveTxid=cleared' : ''}'
      '${refundTxid != null ? ' refundTxid=set' : ''}'
      '${clearRefundTxid ? ' refundTxid=cleared' : ''}'
      '${refundFee != null ? ' refundFee=set' : ''}'
      '${completionTime != null ? ' completed' : ''}',
    );

    await _boltz.storage.store(SwapModel.fromEntity(updated));
    return updated;
  });

  Future<int> getSwapClaimTxSize({
    required String swapId,
    required SwapType swapType,
    required bool isCooperative,
    String? claimAddressForChainSwaps,
    ElectrumConnection? electrum,
  }) async {
    switch (swapType) {
      case SwapType.lightningToBitcoin:
        return await _boltz.getBtcLnClaimTxSize(
          swapId: swapId,
          isCooperative: isCooperative,
          electrum: electrum,
        );
      case SwapType.lightningToLiquid:
        return await _boltz.getLbtcLnClaimTxSize(
          swapId: swapId,
          isCooperative: isCooperative,
          electrum: electrum,
        );
      case SwapType.liquidToBitcoin:
      case SwapType.bitcoinToLiquid:
        return await _boltz.getChainClaimTxSize(
          swapId: swapId,
          claimAddress: claimAddressForChainSwaps!,
          isCooperative: isCooperative,
          counterpartyElectrum: await _electrumConnection(
            isLiquid: swapType == SwapType.liquidToBitcoin,
          ),
          electrum: electrum,
        );
      case SwapType.bitcoinToLightning:
      case SwapType.liquidToLightning:
        throw Exception('Submarine swaps have no claim transaction');
    }
  }

  /// Polls each swap's current status over REST and routes it through the
  /// same status pipeline as websocket events.
  Future<void> reconcileSwaps(List<String> swapIds) =>
      _boltz.reconcileSwaps(swapIds);

  void unsubscribeFromSwaps(List<String> swapIds) {
    _boltz.unsubscribeToSwaps(swapIds);
  }

  void subscribeToSwaps(List<String> swapIds) {
    _boltz.subscribeToSwaps(swapIds);
  }

  Future<List<Swap>> getAllSwaps({String? walletId}) async {
    final allSwapModels = await _boltz.storage.fetchAll(
      walletId: walletId,
      networks: _networks,
    );
    return readableSwaps(allSwapModels);
  }

  Future<List<SwapModel>> _allStoredRows() =>
      _boltz.storage.fetchAll(networks: _networks);

  /// Restores all swaps derivable from the dedicated swap master key via Boltz,
  /// across BTC-LN, LBTC-LN and chain. Identification only (Phase 1); importing
  /// them into local storage is handled separately.
  Future<List<RestoredSwap>> restoreSwaps({
    required NetworkEnv environment,
  }) async {
    if (environment != _environment) {
      throw SwapsException('Restore network does not match its engine');
    }
    final swapMasterKey = await _boltz.getSwapMasterKey(
      environment: environment,
    );
    swapsLog.fine('SWAP_RESTORE: master key loaded');
    final summaries = await _boltz.restoreSwapSummaries(
      swapMasterKey: swapMasterKey,
    );
    swapsLog.fine(
      'SWAP_RESTORE: restore endpoint returned ${summaries.length}',
    );
    return [
      for (final s in summaries)
        RestoredSwap(
          environment: _environment,
          id: s.id,
          kind: _restoredKind(s.kind),
          status: _restoreStatusToSwapStatus(s.status, kind: s.kind),
          recoverable: _restoredRecoverable(s),
          amountSat: s.amount.toInt(),
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            s.createdAt.toInt() * 1000,
          ),
          fromAsset: s.from,
          toAsset: s.to,
        ),
    ];
  }

  /// boltz-dart derives `recoverable` from the raw Boltz status via
  /// `is_resolved()` plus Boltz's own lockup records — Boltz's word, not the
  /// chain's. Boltz's verdict is the default, with one safety-floor
  /// override: a chain swap in a `*.refunded` status only proves Boltz
  /// refunded its OWN lockup — ours may still sit unspent on the sending
  /// chain — so it stays rescuable; if the user lockup turns out spent, the
  /// refund attempt learns that on-chain instead of the swap being hidden
  /// from rescue.
  ///
  /// TODO: replace the status floor with an on-chain check of the user
  /// lockup's outspends once boltz-dart exposes an electrum-backed report
  /// (the current one rides third-party mempool REST — a privacy violation
  /// on custom-electrum setups, and it hangs on dead testnet explorers).
  bool _restoredRecoverable(boltz.RestoredSwapSummary s) {
    final overridden =
        !s.recoverable &&
        s.kind == boltz.SwapType.chain &&
        (s.status == 'transaction.refunded' || s.status == 'swap.refunded');
    swapsLog.fine(
      'SWAP_RESTORE: summary kind=${s.kind.name} '
      'boltzStatus=${_safeRestoreBoltzStatus(s.status)} '
      'recoverable=${overridden || s.recoverable} '
      'source=${overridden ? 'chain_refunded_floor' : 'boltz'}',
    );
    return overridden || s.recoverable;
  }

  static const _knownRestoreBoltzStatuses = <String>{
    'swap.created',
    'swap.expired',
    'swap.refunded',
    'swap.error',
    'transaction.mempool',
    'transaction.claim.pending',
    'transaction.claimed',
    'transaction.confirmed',
    'transaction.refunded',
    'transaction.failed',
    'transaction.lockupFailed',
    'transaction.server.mempool',
    'transaction.server.confirmed',
    'transaction.direct',
    'invoice.set',
    'invoice.pending',
    'invoice.paid',
    'invoice.failedToPay',
    'invoice.settled',
    'invoice.expired',
    'minerfee.paid',
  };

  String _safeRestoreBoltzStatus(String status) =>
      _knownRestoreBoltzStatuses.contains(status) ? status : 'unknown';

  // Submarine = on-chain → Lightning (Lightning Send); Reverse = Lightning →
  // on-chain (Lightning Receive); Chain = cross-chain.
  RestoredSwapKind _restoredKind(boltz.SwapType kind) => switch (kind) {
    boltz.SwapType.submarine => RestoredSwapKind.lightningSend,
    boltz.SwapType.reverse => RestoredSwapKind.lightningReceive,
    boltz.SwapType.chain => RestoredSwapKind.crossChain,
  };

  // Coarse mapping of the raw boltz status to the app's status for list display.
  // The rescue flow reconciles the precise per-type state (e.g. a chain
  // `transaction.claimed` where the user's own claim is still pending).
  SwapStatus _restoreStatusToSwapStatus(
    String boltzStatus, {
    required boltz.SwapType kind,
  }) {
    switch (boltzStatus) {
      case 'transaction.claimed':
      case 'invoice.settled':
      case 'transaction.direct':
        return SwapStatus.completed;
      case 'swap.refunded':
      case 'transaction.refunded':
        return SwapStatus.refunded;
      case 'swap.expired':
      case 'invoice.expired':
        return SwapStatus.expired;
      case 'transaction.lockupFailed':
      case 'transaction.failed':
      case 'invoice.failedToPay':
      case 'swap.error':
        return SwapStatus.failed;
      // Boltz's lockup on a reverse swap, but OUR lockup on a submarine or
      // chain swap: funds in flight, nothing for us to claim.
      case 'transaction.mempool':
      case 'transaction.confirmed':
        return kind == boltz.SwapType.reverse
            ? SwapStatus.claimable
            : SwapStatus.paid;
      case 'transaction.server.mempool':
      case 'transaction.server.confirmed':
        return SwapStatus.claimable;
      // For a submarine swap these mean the coop-close window, not a user
      // claim — storing `claimable` wedged rescued submarine swaps in a
      // state the type can never legally hold.
      case 'transaction.claim.pending':
      case 'invoice.paid':
        return SwapStatus.canCoop;
      default:
        return SwapStatus.pending;
    }
  }

  // Whether an LN swap's on-chain leg is Liquid (vs Bitcoin). Boltz labels pure
  // BTC lightning swaps "BTC"->"BTC"; anything else involves L-BTC.
  bool _lnSwapIsLiquid(RestoredSwap r) =>
      !(r.fromAsset == 'BTC' && r.toAsset == 'BTC');

  /// Rebuilds a restored swap's full object from Boltz, persists it (secure
  /// blob + local row) under the given wallets, and hands it to the watcher so
  /// an orphaned claim/refund can be completed. [sendWalletId] funds the
  /// lockup/refund side; [receiveWalletId] receives the claim (required for
  /// reverse, optional for chain).
  Future<Swap> rescueSwap({
    required RestoredSwap restored,
    required String sendWalletId,
    String? receiveWalletId,
    required String btcElectrumUrl,
    required String lbtcElectrumUrl,
    int? confirmedLockupSat,
  }) async {
    if (restored.environment != _environment) {
      throw SwapsException('Restored swap belongs to another network');
    }
    final claimLockupSat = restored.expectedLockupSat(
      seenOnChainSat: confirmedLockupSat,
    );

    final swapMasterKey = await _boltz.getSwapMasterKey(
      environment: _environment,
    );
    final creationTime = restored.createdAt.millisecondsSinceEpoch;
    // A refund-action swap with funds still locked on-chain is stored as
    // refundable (not the terminal failed/expired/refunded the restore status
    // maps to) so the watcher actually drives the refund. If the lockup turns
    // out to be already gone the refund attempt resolves it terminally.
    // Only submarine and chain swaps are user-refundable; a reverse swap is
    // claimed, never refunded, and the watcher has no refundable action for it.
    final isUserRefundable =
        restored.kind == RestoredSwapKind.lightningSend ||
        restored.kind == RestoredSwapKind.crossChain;
    final status =
        isUserRefundable && restored.recoverable && restored.isRefundAction
        ? SwapStatus.refundable.name
        : restored.status.name;
    final id = restored.id;
    final isLiquid = _lnSwapIsLiquid(restored);
    final SwapModel model;
    switch (restored.kind) {
      case RestoredSwapKind.lightningReceive:
        if (isLiquid) {
          final restoredSwaps = await _boltz.restoreLbtcLnSwaps(
            swapMasterKey: swapMasterKey,
            electrumUrl: lbtcElectrumUrl,
          );
          _logSkippedRestores(restoredSwaps.skipped);
          final obj = restoredSwaps.swaps.firstWhere(
            (s) => s.id == id,
            orElse: () => _missingFromRestore(id, restoredSwaps.skipped),
          );
          await _storeRescued(
            _network(isLiquid: true),
            id,
            await obj.toJson(),
            claimLockupSat,
          );
          model = SwapModel.lnReceive(
            id: obj.id,
            type: SwapType.lightningToLiquid.name,
            recovered: true,
            expectedOnchainAmount: claimLockupSat,
            boltzFees: await _recoveredBoltzFee(
              SwapType.lightningToLiquid,
              obj.outAmount.toInt(),
            ),
            status: status,
            network: swapNetworkForType(
              SwapType.lightningToLiquid,
              _environment,
            ).persistenceCode,
            keyIndex: obj.keyIndex.toInt(),
            creationTime: creationTime,
            receiveWalletId: receiveWalletId!,
            invoice: obj.invoice,
          );
        } else {
          final restoredSwaps = await _boltz.restoreBtcLnSwaps(
            swapMasterKey: swapMasterKey,
            electrumUrl: btcElectrumUrl,
          );
          _logSkippedRestores(restoredSwaps.skipped);
          final obj = restoredSwaps.swaps.firstWhere(
            (s) => s.id == id,
            orElse: () => _missingFromRestore(id, restoredSwaps.skipped),
          );
          await _storeRescued(
            _network(isLiquid: false),
            id,
            await obj.toJson(),
            claimLockupSat,
          );
          model = SwapModel.lnReceive(
            id: obj.id,
            type: SwapType.lightningToBitcoin.name,
            recovered: true,
            expectedOnchainAmount: claimLockupSat,
            boltzFees: await _recoveredBoltzFee(
              SwapType.lightningToBitcoin,
              obj.outAmount.toInt(),
            ),
            status: status,
            network: swapNetworkForType(
              SwapType.lightningToBitcoin,
              _environment,
            ).persistenceCode,
            keyIndex: obj.keyIndex.toInt(),
            creationTime: creationTime,
            receiveWalletId: receiveWalletId!,
            invoice: obj.invoice,
          );
        }
      case RestoredSwapKind.lightningSend:
        if (isLiquid) {
          final restoredSwaps = await _boltz.restoreLbtcLnSwaps(
            swapMasterKey: swapMasterKey,
            electrumUrl: lbtcElectrumUrl,
          );
          _logSkippedRestores(restoredSwaps.skipped);
          final obj = restoredSwaps.swaps.firstWhere(
            (s) => s.id == id,
            orElse: () => _missingFromRestore(id, restoredSwaps.skipped),
          );
          await _storeRescued(
            _network(isLiquid: true),
            id,
            await obj.toJson(),
            null,
          );
          model = SwapModel.lnSend(
            id: obj.id,
            type: SwapType.liquidToLightning.name,
            recovered: true,
            boltzFees: await _recoveredBoltzFee(
              SwapType.liquidToLightning,
              obj.outAmount.toInt(),
            ),
            status: status,
            network: swapNetworkForType(
              SwapType.liquidToLightning,
              _environment,
            ).persistenceCode,
            keyIndex: obj.keyIndex.toInt(),
            creationTime: creationTime,
            sendWalletId: sendWalletId,
            invoice: obj.invoice,
            paymentAddress: obj.scriptAddress,
            paymentAmount: obj.outAmount.toInt(),
          );
        } else {
          final restoredSwaps = await _boltz.restoreBtcLnSwaps(
            swapMasterKey: swapMasterKey,
            electrumUrl: btcElectrumUrl,
          );
          _logSkippedRestores(restoredSwaps.skipped);
          final obj = restoredSwaps.swaps.firstWhere(
            (s) => s.id == id,
            orElse: () => _missingFromRestore(id, restoredSwaps.skipped),
          );
          await _storeRescued(
            _network(isLiquid: false),
            id,
            await obj.toJson(),
            null,
          );
          model = SwapModel.lnSend(
            id: obj.id,
            type: SwapType.bitcoinToLightning.name,
            recovered: true,
            boltzFees: await _recoveredBoltzFee(
              SwapType.bitcoinToLightning,
              obj.outAmount.toInt(),
            ),
            status: status,
            network: swapNetworkForType(
              SwapType.bitcoinToLightning,
              _environment,
            ).persistenceCode,
            keyIndex: obj.keyIndex.toInt(),
            creationTime: creationTime,
            sendWalletId: sendWalletId,
            invoice: obj.invoice,
            paymentAddress: obj.scriptAddress,
            paymentAmount: obj.outAmount.toInt(),
          );
        }
      case RestoredSwapKind.crossChain:
        final restoredSwaps = await _boltz.restoreChainSwaps(
          swapMasterKey: swapMasterKey,
          btcElectrumUrl: btcElectrumUrl,
          lbtcElectrumUrl: lbtcElectrumUrl,
        );
        _logSkippedRestores(restoredSwaps.skipped);
        final obj = restoredSwaps.swaps.firstWhere(
          (s) => s.id == id,
          orElse: () => _missingFromRestore(id, restoredSwaps.skipped),
        );
        await _storeRescued(
          swapNetworkForType(
            restored.fromAsset == 'BTC'
                ? SwapType.bitcoinToLiquid
                : SwapType.liquidToBitcoin,
            _environment,
          ),
          id,
          await obj.toJson(),
          claimLockupSat,
        );
        final lockupTxid = await _boltz.chainSwapUserLockupTxid(obj);
        model = SwapModel.chain(
          id: obj.id,
          type: restored.fromAsset == 'BTC'
              ? SwapType.bitcoinToLiquid.name
              : SwapType.liquidToBitcoin.name,
          recovered: true,
          expectedOnchainAmount: claimLockupSat,
          boltzFees: await _recoveredBoltzFee(
            restored.fromAsset == 'BTC'
                ? SwapType.bitcoinToLiquid
                : SwapType.liquidToBitcoin,
            obj.outAmount.toInt(),
          ),
          status: status,
          network: swapNetworkForType(
            restored.fromAsset == 'BTC'
                ? SwapType.bitcoinToLiquid
                : SwapType.liquidToBitcoin,
            _environment,
          ).persistenceCode,
          keyIndex: obj.refundIndex.toInt(),
          creationTime: creationTime,
          sendWalletId: sendWalletId,
          receiveWalletId: receiveWalletId,
          sendTxid: lockupTxid,
          paymentAddress: obj.scriptAddress,
          paymentAmount: obj.outAmount.toInt(),
        );
    }

    // Same per-swap lock as every other writer, so this store can't land in
    // the middle of a concurrent fetch-merge-store of the same swap. An
    // existing row keeps what it recorded; the rescue only fills the rest.
    final stored = await _mutate(model.id, () async {
      final existing = await _fetchModel(model.id);
      final merged = existing == null
          ? model
          : mergeRescuedSwap(existing, model);
      await _boltz.storage.store(merged);
      return merged;
    });
    subscribeToSwaps([id]);
    await reconcileSwaps([id]);
    swapsLog.fine('SWAP_RESTORE: rescued swap type=${stored.runtimeType}');
    return stored.toEntity();
  }

  Future<void> _storeRescued(
    Network network,
    String swapId,
    String restoredBlob,
    int? confirmedLockupSat,
  ) => _boltz.storage.mutate(network, swapId, () async {
    final stored = await _boltz.storage.storedSwapBlob(network, swapId);
    await _boltz.storage.storeSwapBlob(
      network,
      swapId,
      rescuedSwapBlob(
        stored: stored,
        restored: restoredBlob,
        confirmedLockupSat: confirmedLockupSat,
      ),
    );
  });

  Future<RescueLockupAmounts> _rescueLockupAmounts(
    RestoredSwap restored,
  ) async {
    if (restored.environment != _environment) {
      throw SwapsException('Restored swap belongs to another network');
    }
    if (!restored.claimsProviderLockup) return const RescueLockupAmounts();
    await _ensureMasterKey();
    final swapMasterKey = await _boltz.getSwapMasterKey(
      environment: _environment,
    );
    final id = restored.id;
    final btcElectrum = await _electrumConnection(isLiquid: false);
    final lbtcElectrum = await _electrumConnection(isLiquid: true);
    final providerLockupSat = await _boltz.restoredServerLockupAmount(
      swapMasterKey: swapMasterKey,
      swapId: id,
      btcElectrum: btcElectrum,
      lbtcElectrum: lbtcElectrum,
    );
    switch (restored.kind) {
      case RestoredSwapKind.lightningSend:
        return const RescueLockupAmounts();
      case RestoredSwapKind.lightningReceive:
        return RescueLockupAmounts(providerLockupSat: providerLockupSat);
      case RestoredSwapKind.crossChain:
        var obj = await _storedOrNull(
          () => _boltz.fetchChainSwap(
            swapNetworkForType(
              restored.fromAsset == 'BTC'
                  ? SwapType.bitcoinToLiquid
                  : SwapType.liquidToBitcoin,
              _environment,
            ),
            id,
          ),
        );
        if (obj == null) {
          final restoredSwaps = await _boltz.restoreChainSwaps(
            swapMasterKey: swapMasterKey,
            btcElectrumUrl: btcElectrum.url,
            lbtcElectrumUrl: lbtcElectrum.url,
          );
          obj = restoredSwaps.swaps.firstWhere(
            (s) => s.id == id,
            orElse: () => _missingFromRestore(id, restoredSwaps.skipped),
          );
        }
        return RescueLockupAmounts(
          providerLockupSat: providerLockupSat,
          ownLockupSat: await _boltz.chainOwnLockupAmount(
            obj,
            btcElectrum: btcElectrum,
            lbtcElectrum: lbtcElectrum,
          ),
        );
    }
  }

  Future<T?> _storedOrNull<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on SwapsException {
      return null;
    }
  }

  void _logSkippedRestores(List<boltz.SkippedRestoreSwap> skipped) {
    for (final _ in skipped) {
      swapsLog.warning('SWAP_RESTORE: skipped non-rebuildable swap');
    }
  }

  Never _missingFromRestore(String id, List<boltz.SkippedRestoreSwap> skipped) {
    for (final s in skipped) {
      if (s.id == id) {
        throw 'swap $id could not be rebuilt from restore: ${s.error}';
      }
    }
    throw 'swap $id not returned by boltz restore (possibly beyond gap limit)';
  }

  /// Boltz's percentage service fee is stable, so for a recovered swap we
  /// recompute it from the live fees (rate × amount) rather than guess. Miner /
  /// network fees are NOT recomputed here — they're derived in the UI from the
  /// actual on-chain sent/received amounts. Returns null if the rate is
  /// unavailable (the swap is still rescued; the fee row is just hidden).
  Future<int?> _recoveredBoltzFee(SwapType type, int amount) async {
    try {
      final fees = await _boltz.getSwapFees(type);
      if (fees.boltzPercent == null) return null;
      return fees.boltzFeeFromPercent(amount);
    } catch (_) {
      return null;
    }
  }

  Future<Swap?> byTxId(String txId) async {
    final swapModel = await _boltz.storage.fetchByTxId(
      networks: _networks,
      txId: txId,
    );
    if (swapModel == null) {
      return null; // No swap found for the given txId
    }
    return swapModel.toEntity();
  }

  Future<(SwapLimits, SwapFees)> getSwapLimitsAndFees(SwapType type) async {
    switch (type) {
      case SwapType.lightningToBitcoin:
        final (min, max) = await _boltz.getBtcReverseSwapLimits();
        final fees = await _boltz.getSwapFees(type);
        return (SwapLimits(min: min, max: max), fees);
      case SwapType.lightningToLiquid:
        final (min, max) = await _boltz.getLbtcReverseSwapLimits();
        final fees = await _boltz.getSwapFees(type);
        return (SwapLimits(min: min, max: max), fees);
      case SwapType.liquidToLightning:
        final (min, max) = await _boltz.getLbtcSubmarineSwapLimits();
        final fees = await _boltz.getSwapFees(type);
        return (SwapLimits(min: min, max: max), fees);
      case SwapType.bitcoinToLightning:
        final (min, max) = await _boltz.getBtcSubmarineSwapLimits();
        final fees = await _boltz.getSwapFees(type);
        return (SwapLimits(min: min, max: max), fees);
      case SwapType.liquidToBitcoin:
        final (min, max) = await _boltz.getLbtcToBtcChainSwapLimits();
        final fees = await _boltz.getSwapFees(type);
        return (SwapLimits(min: min, max: max), fees);
      case SwapType.bitcoinToLiquid:
        final (min, max) = await _boltz.getBtcToLbtcChainSwapLimits();
        final fees = await _boltz.getSwapFees(type);
        return (SwapLimits(min: min, max: max), fees);
    }
  }

  Future<SwapLimits> limits(SwapType type) async {
    final (limits, _) = await getSwapLimitsAndFees(type);
    return limits;
  }

  Future<void> markLockupBroadcast({
    required String swapId,
    required String txid,
    int? lockupFeeSat,
  }) => updatePaidSendSwap(
    swapId: swapId,
    txid: txid,
    absoluteFees: lockupFeeSat,
  );

  Future<Invoice> decodeInvoice({required String invoice}) async {
    final (sats, expired, bip21, description) = await _boltz.decodeInvoice(
      invoice,
    );
    return Invoice(
      sats: sats,
      isExpired: expired,
      magicBip21: bip21,
      description: (description != null && description.trim().isNotEmpty)
          ? description.trim()
          : null,
    );
  }

  Future<LnSendSwap?> getSendSwapByInvoice({
    required String invoice,
    required String walletId,
    required SwapType type,
  }) async {
    final allSwaps = await _boltz.storage.fetchAll(
      walletId: walletId,
      networks: _networks,
    );
    for (final swapModel in allSwaps) {
      final swap = swapModel.toEntity();
      if (swap.type == SwapType.lightningToBitcoin ||
          swap.type == SwapType.lightningToLiquid) {
        continue;
      }
      if (swap is LnSendSwap &&
          swap.invoice.toLowerCase() == invoice.toLowerCase() &&
          swap.status == SwapStatus.pending &&
          swap.walletId == walletId &&
          swap.type == type) {
        return swap;
      }
    }
    return null;
  }

  Future<int> getSwapRefundTxSize({
    required String swapId,
    required SwapType swapType,
    bool isCooperative = true,
    String? refundAddressForChainSwaps,
    ElectrumConnection? electrum,
  }) async {
    switch (swapType) {
      case SwapType.lightningToBitcoin:
        return 0;
      case SwapType.lightningToLiquid:
        return 0;
      case SwapType.liquidToLightning:
        return await _boltz.getLbtLnRefundTxSize(
          swapId: swapId,
          isCooperative: isCooperative,
          electrum: electrum,
        );
      case SwapType.bitcoinToLightning:
        return await _boltz.getBtcLnRefundTxSize(
          swapId: swapId,
          isCooperative: isCooperative,
          electrum: electrum,
        );
      case SwapType.liquidToBitcoin:
      case SwapType.bitcoinToLiquid:
        return await _boltz.getChainRefundTxSize(
          swapId: swapId,
          isCooperative: isCooperative,
          refundAddress: refundAddressForChainSwaps!,
          counterpartyElectrum: await _electrumConnection(
            isLiquid: swapType == SwapType.bitcoinToLiquid,
          ),
          electrum: electrum,
        );
    }
  }

  Future<String?> getSendSwapPreimage({required String swapId}) async {
    final swap = await getSwap(swapId: swapId);
    if (swap is! LnSendSwap) {
      throw Exception('Swap is not a send swap');
    }
    switch (swap.type) {
      case SwapType.bitcoinToLightning:
        return await _boltz.getBtcLnSwapPreimage(swapId: swapId);
      case SwapType.liquidToLightning:
        return await _boltz.getLbtcLnSwapPreimage(swapId: swapId);
      default:
        throw Exception('Swap type does not support preimage');
    }
  }

  /// Lists the spends of the swap's lockup tx outputs, one per spent vout.
  /// An entry proves only that an output was spent — never that we were
  /// paid; callers must verify a spender against their own wallet before
  /// settling the swap on it.
  Future<List<SwapTxOutspend>> checkLockupOutspends({
    required String swapId,
    required SwapType swapType,
    required Network network,
    outspend.SwapDirection? swapDirection,
    bool isClaim = true,
  }) async {
    final models = await _boltz.checkLockupOutspends(
      swapId: swapId,
      swapType: swapType,
      network: network,
      swapDirection: swapDirection,
      isClaim: isClaim,
    );
    return models.map((model) => model.toEntity()).toList();
  }

  /// Fingerprint of the default bitcoin wallet for this environment; null
  /// when none exists. Used by the seed viewer's swap-key usecases.
  Future<String?> defaultBitcoinFingerprint() async {
    final wallets = await _wallets(environment: _environment);
    for (final w in wallets) {
      if (w.isDefault && !w.isLiquid && w.fingerprint.isNotEmpty) {
        return w.fingerprint;
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------
  // SwapResolver and BoltzSwaps
  // ---------------------------------------------------------------------

  /// Runs [action] and reduces a failure to a [SwapsFailure]. Programmer
  /// errors (`Error`) are not failures and propagate.
  Future<Result<T, SwapsFailure>> _guard<T>(
    Future<T> Function() action, {
    SwapsFailure Function(Object error) classify = classifySwapsFailure,
  }) async {
    try {
      return Ok(await action());
    } catch (e) {
      if (e is Error) rethrow;
      return Err(classify(e));
    }
  }

  Future<Result<T, SwapsFailure>> _guardResult<T>(
    Future<Result<T, SwapsFailure>> Function() action, {
    SwapsFailure Function(Object error) classify = classifySwapsFailure,
  }) async {
    return (await _guard(
      action,
      classify: classify,
    )).fold((result) => result, (failure) => Err(failure));
  }

  @override
  NetworkEnv get environment => _environment;

  @override
  bool get isTestnet => _environment == NetworkEnv.testnet;

  @override
  Stream<Swap> get updates => swapUpdatesStream;

  @override
  void listen(List<String> swapIds) => subscribeToSwaps(swapIds);

  @override
  Future<Result<void, SwapsFailure>> reconcile(List<String> swapIds) =>
      _guard(() => reconcileSwaps(swapIds));

  @override
  Future<Result<Swap, SwapsFailure>> resolve(
    Swap swap,
  ) => _guardResult(() async {
    _requireEffectAdmission();
    var current = await getSwap(swapId: swap.id);
    current = await resolvePendingLockup(current);
    current = await reconcileLockupTxid(current);
    final Result<Object?, SwapsFailure>? action = switch (current.nextAction) {
      SwapAction.claim => await _claimToTheEnd(current),
      SwapAction.refund => await refund(current),
      SwapAction.coopSign => await _coopSigned(current),
      SwapAction.none when await _settleOnEvidence(current) => const Ok(null),
      SwapAction.none when _mayStillCoopSign(current) => await _lateCoopSign(
        current,
      ),
      SwapAction.none => await _claimOrTimeoutRefund(current),
    };
    return switch (action) {
      Err(:final failure) => Err(failure),
      Ok() => Ok(await getSwap(swapId: current.id)),
      null => Ok(current),
    };
  });

  /// Claims [swap]. When the claim ended the swap because Boltz's lockup is
  /// spent without our claim, a chain swap goes straight on to the refund of
  /// its own lockup instead of waiting for the next pass.
  Future<Result<Object?, SwapsFailure>> _claimToTheEnd(
    Swap swap, {
    bool scriptPathOnly = false,
  }) async {
    final result = await claim(swap, scriptPathOnly: scriptPathOnly);
    if (result case Err(failure: SwapsServerLockupSpentFailure())) {
      final ended = await getSwap(swapId: swap.id);
      return ended.nextAction == SwapAction.refund
          ? refund(ended, scriptPathOnly: scriptPathOnly)
          : const Ok(null);
    }
    return result;
  }

  /// A send completed on its verified preimage is co-signed for Boltz's
  /// claim: once when it completes and once more on Boltz's next status for
  /// it, so Boltz is not left to the slower script path.
  bool _mayStillCoopSign(Swap swap) => switch (swap) {
    LnSendSwap(
      :final id,
      status: SwapStatus.completed,
      preimage: _?,
      sendTxid: _?,
      refundTxid: null,
    ) =>
      !_lateCoopSignTried.contains(id),
    _ => false,
  };

  Future<Result<Object?, SwapsFailure>?> _lateCoopSign(
    Swap swap, {
    bool remember = true,
  }) async {
    if (remember) _lateCoopSignTried.add(swap.id);
    try {
      await coopSign(swap);
      _lateCoopSignTried.add(swap.id);
      return const Ok(null);
    } catch (e) {
      if (e is Error) rethrow;
      return null;
    }
  }

  Future<Result<Object?, SwapsFailure>> _coopSigned(Swap swap) async {
    await coopSign(swap);
    return const Ok(null);
  }

  /// A swap with nothing to act on yet. One whose provider lockup was
  /// reported only unconfirmed is claimed once the user's own chain source
  /// holds it; a claim always comes first. Only when there is no provider
  /// lockup to claim does a swap holding our lockup a day on fall back to
  /// the script-path refund, which the chain refuses until our timelock
  /// passes.
  Future<Result<Object?, SwapsFailure>?> _claimOrTimeoutRefund(
    Swap swap, {
    bool scriptPathOnly = false,
  }) async {
    if (swap.awaitsServerLockupConfirmation) {
      final claimed = await _claimToTheEnd(
        swap,
        scriptPathOnly: scriptPathOnly,
      );
      if (claimed is! Err<Object?, SwapsFailure> ||
          claimed.failure is! SwapsLockupNotVisibleFailure) {
        return claimed;
      }
    }
    if (swap.awaitsTimeoutRefund(DateTime.now())) {
      return refund(swap, scriptPathOnly: true);
    }
    return null;
  }

  /// The id of another stored swap that already records [txid], if any.
  Future<String?> _swapRecordingTxid(
    String txid, {
    required String except,
  }) async {
    for (final row in await _allStoredRows()) {
      if (row.id == except) continue;
      final recorded = switch (row) {
        LnReceiveSwapModel(:final receiveTxid) => [receiveTxid],
        LnSendSwapModel(:final sendTxid, :final refundTxid) => [
          sendTxid,
          refundTxid,
        ],
        ChainSwapModel(
          :final sendTxid,
          :final receiveTxid,
          :final refundTxid,
        ) =>
          [sendTxid, receiveTxid, refundTxid],
      };
      if (recorded.contains(txid)) return row.id;
    }
    return null;
  }

  /// Completes a swap Boltz reported settled once our own evidence agrees: a
  /// send on a preimage that hashes to the invoice's payment hash, a direct
  /// payment on its incoming transaction in the receiving wallet paying at
  /// least the amount the swap promised (and on no other swap). Returns
  /// whether the swap was completed.
  Future<bool> _settleOnEvidence(Swap swap) async {
    switch (swap) {
      case LnSendSwap(status: SwapStatus.paid, sendTxid: _?, :final invoice):
        final String? preimage;
        try {
          preimage =
              swap.preimage ?? await getSendSwapPreimage(swapId: swap.id);
        } catch (_) {
          return false;
        }
        if (preimage == null ||
            !preimageMatchesInvoice(preimage: preimage, invoice: invoice)) {
          return false;
        }
        await updateSwapFields(
          swap.id,
          preimage: preimage,
          status: SwapStatus.completed,
          completionTime: DateTime.now(),
        );
        swapsLog.fine('SWAPS: swap completed on verified preimage');
        await _lateCoopSign(swap.copyWith(preimage: preimage), remember: false);
        return true;
      case LnReceiveSwap(
        status: SwapStatus.paid,
        wasDirectPayment: true,
        :final receiveTxid?,
        :final receiveWalletId,
      ):
        final txs = await _walletTxs(receiveWalletId);
        if (txs == null) return false;
        final tx = txs.where((tx) => tx.txId == receiveTxid).firstOrNull;
        if (tx == null || !tx.isIncoming) return false;
        final expectedSat = swap.receieveAmount;
        if (expectedSat == null || expectedSat <= 0) {
          swapsLog.warning(
            'SWAPS: direct payment has no expected amount — not completed',
          );
          return false;
        }
        if (tx.receivedSat < expectedSat) {
          swapsLog.warning(
            'SWAPS: direct payment below the expected amount — not completed '
            'received=${tx.receivedSat} expected=$expectedSat',
          );
          return false;
        }
        final recordedOn = await _swapRecordingTxid(
          receiveTxid,
          except: swap.id,
        );
        if (recordedOn != null) {
          swapsLog.warning(
            'SWAPS: direct payment already belongs to another swap — ignoring',
          );
          return false;
        }
        await updateSwapFields(
          swap.id,
          status: SwapStatus.completed,
          completionTime: DateTime.now(),
        );
        swapsLog.fine('SWAPS: direct payment seen in wallet');
        return true;
      default:
        return false;
    }
  }

  @override
  Future<Result<Swap, SwapsFailure>> resolveScriptPath(Swap swap) =>
      _guardResult(() async {
        _requireEffectAdmission();
        final current = await getSwap(swapId: swap.id);
        final action = switch (current.nextAction) {
          SwapAction.claim => await _claimToTheEnd(
            current,
            scriptPathOnly: true,
          ),
          SwapAction.refund => await refund(current, scriptPathOnly: true),
          SwapAction.none => await _claimOrTimeoutRefund(
            current,
            scriptPathOnly: true,
          ),
          SwapAction.coopSign => null,
        };
        return switch (action) {
          Err(:final failure) => Err(failure),
          Ok() => Ok(await getSwap(swapId: current.id)),
          null => Ok(current),
        };
      });

  @override
  Future<Result<void, SwapsFailure>> verifyCompletions() =>
      _guard(_verifyCompletions);

  @override
  Future<Result<Swap, SwapsFailure>> recordPendingLockup({
    required String swapId,
    required String signedTx,
  }) => _guard(() => _recordPendingLockup(swapId: swapId, signedTx: signedTx));

  @override
  Future<Result<void, SwapsFailure>> dropPendingLockup(String swapId) =>
      _guard(() => _dropPendingLockup(swapId));

  @override
  Future<Result<Swap, SwapsFailure>> recordLockup({
    required String swapId,
    required String txid,
    int? lockupFeeSat,
  }) => _guard(() async {
    await updatePaidSendSwap(
      swapId: swapId,
      txid: txid,
      absoluteFees: lockupFeeSat,
    );
    return getSwap(swapId: swapId);
  });

  @override
  Future<Result<List<RestoredSwap>, SwapsFailure>> restore() =>
      _guard(_restore);

  @override
  Future<Result<RescueLockupAmounts, SwapsFailure>> rescueLockupAmounts(
    RestoredSwap restored,
  ) => _guard(() => _rescueLockupAmounts(restored));

  @override
  Future<Result<Swap, SwapsFailure>> rescue(
    RestoredSwap restored, {
    required String walletId,
    int? confirmedLockupSat,
  }) => _guard(
    () => _rescue(
      restored,
      walletId: walletId,
      confirmedLockupSat: confirmedLockupSat,
    ),
  );

  @override
  Future<Result<(SwapLimits, SwapFees), SwapsFailure>> limitsAndFees(
    SwapType type,
  ) => _guard(
    () => getSwapLimitsAndFees(type),
    classify: classifySwapCreationFailure,
  );

  @override
  Stream<SwapServerConnectionEvent> get serverConnection =>
      _boltz.connectionStream;

  @override
  Future<Result<void, SwapsFailure>> checkServer() => _guard(
    () => _boltz.updateFees(swapType: SwapType.bitcoinToLightning),
    classify: classifySwapCreationFailure,
  );

  Future<ElectrumConnection> _electrumConnection({required bool isLiquid}) =>
      _electrum.run(
        isLiquid: isLiquid,
        environment: _environment,
        operation: (connection) async => connection,
      );

  Future<String> _electrumUrl({required bool isLiquid}) async =>
      (await _electrumConnection(isLiquid: isLiquid)).url;

  /// Refuses a wallet that is unknown or not on [isLiquid]'s chain, before
  /// anything is created.
  Future<void> _requireWallet(String walletId, {required bool isLiquid}) async {
    final wallets = await _wallets(environment: _environment);
    final wallet = wallets.where((w) => w.id == walletId).firstOrNull;
    if (wallet == null || wallet.isLiquid != isLiquid) {
      throw SwapsException(
        'wallet is not a ${isLiquid ? 'Liquid' : 'Bitcoin'} wallet here',
      );
    }
  }

  Future<void> _requireWithinLimits(SwapType type, int amountSat) async {
    final (limits, _) = await getSwapLimitsAndFees(type);
    if (!limits.accepts(amountSat)) {
      throw SwapsAmountOutOfLimitsException(
        minSat: limits.min,
        maxSat: limits.max,
      );
    }
  }

  @override
  Future<Result<LnReceiveSwap, SwapsFailure>> createLightningToBitcoinSwap({
    required String walletId,
    required int amountSat,
    String? description,
  }) => _createLightningReceive(
    type: SwapType.lightningToBitcoin,
    walletId: walletId,
    amountSat: amountSat,
    description: description,
  );

  @override
  Future<Result<LnReceiveSwap, SwapsFailure>> createLightningToLiquidSwap({
    required String walletId,
    required int amountSat,
    String? description,
  }) => _createLightningReceive(
    type: SwapType.lightningToLiquid,
    walletId: walletId,
    amountSat: amountSat,
    description: description,
  );

  Future<Result<LnReceiveSwap, SwapsFailure>> _createLightningReceive({
    required SwapType type,
    required String walletId,
    required int amountSat,
    String? description,
  }) => _guardResult(() async {
    final toLiquid = type == SwapType.lightningToLiquid;
    await _requireWallet(walletId, isLiquid: toLiquid);
    await _requireWithinLimits(type, amountSat);
    await _ensureMasterKey();
    final electrum = await _electrumConnection(isLiquid: toLiquid);
    final String claimAddress;
    switch (await _newAddressFor(walletId)) {
      case Ok(:final value):
        claimAddress = value;
      case Err(:final failure):
        return Err(failure);
    }
    return Ok(
      await _created(
        toLiquid
            ? _boltzCreateLightningToLiquidSwap(
                walletId: walletId,
                amountSat: amountSat,
                electrum: electrum,
                claimAddress: claimAddress,
                description: description,
              )
            : _boltzCreateLightningToBitcoinSwap(
                walletId: walletId,
                amountSat: amountSat,
                electrum: electrum,
                claimAddress: claimAddress,
                description: description,
              ),
      ),
    );
  }, classify: classifySwapCreationFailure);

  @override
  Future<Result<LnSendSwap, SwapsFailure>> createBitcoinToLightningSwap({
    required String walletId,
    required String invoice,
  }) => _createLightningSend(
    type: SwapType.bitcoinToLightning,
    walletId: walletId,
    invoice: invoice,
  );

  @override
  Future<Result<LnSendSwap, SwapsFailure>> createLiquidToLightningSwap({
    required String walletId,
    required String invoice,
  }) => _createLightningSend(
    type: SwapType.liquidToLightning,
    walletId: walletId,
    invoice: invoice,
  );

  Future<Result<LnSendSwap, SwapsFailure>> _createLightningSend({
    required SwapType type,
    required String walletId,
    required String invoice,
  }) => _guard(() async {
    final fromLiquid = type == SwapType.liquidToLightning;
    await _requireWallet(walletId, isLiquid: fromLiquid);
    // Boltz refuses a second swap for the same invoice: reuse ours while
    // nothing was locked into it, and refuse while one is in progress.
    final pending = await getSendSwapByInvoice(
      invoice: invoice,
      walletId: walletId,
      type: type,
    );
    if (pending != null) {
      await reconcileSwaps([pending.id]);
      final current = await getSwap(swapId: pending.id);
      if (current is LnSendSwap &&
          current.status == SwapStatus.pending &&
          current.sendTxid == null &&
          !current.hasPendingLockup) {
        return current;
      }
      throw const SwapInProgressException();
    }
    final decoded = await decodeInvoice(invoice: invoice);
    await _requireWithinLimits(type, decoded.sats);
    await _ensureMasterKey();
    final electrum = await _electrumConnection(isLiquid: fromLiquid);
    return _created(
      fromLiquid
          ? _boltzCreateLiquidToLightningSwap(
              walletId: walletId,
              invoice: invoice,
              electrum: electrum,
            )
          : _boltzCreateBitcoinToLightningSwap(
              walletId: walletId,
              invoice: invoice,
              electrum: electrum,
            ),
    );
  }, classify: classifySwapCreationFailure);

  @override
  Future<Result<ChainSwap, SwapsFailure>> createBitcoinToLiquidSwap({
    required String sendWalletId,
    required int amountSat,
    required ChainSwapDestination destination,
  }) => _createChain(
    type: SwapType.bitcoinToLiquid,
    sendWalletId: sendWalletId,
    amountSat: amountSat,
    destination: destination,
  );

  @override
  Future<Result<ChainSwap, SwapsFailure>> createLiquidToBitcoinSwap({
    required String sendWalletId,
    required int amountSat,
    required ChainSwapDestination destination,
  }) => _createChain(
    type: SwapType.liquidToBitcoin,
    sendWalletId: sendWalletId,
    amountSat: amountSat,
    destination: destination,
  );

  Future<Result<ChainSwap, SwapsFailure>> _createChain({
    required SwapType type,
    required String sendWalletId,
    required int amountSat,
    required ChainSwapDestination destination,
  }) => _guard(() async {
    final fromLiquid = type == SwapType.liquidToBitcoin;
    await _requireWallet(sendWalletId, isLiquid: fromLiquid);
    if (destination case ToWallet(:final walletId)) {
      await _requireWallet(walletId, isLiquid: !fromLiquid);
    }
    await _requireWithinLimits(type, amountSat);
    await _ensureMasterKey();
    final btcElectrum = await _electrumConnection(isLiquid: false);
    final lbtcElectrum = await _electrumConnection(isLiquid: true);
    final (receiveWalletId, externalRecipientAddress) = switch (destination) {
      ToWallet(:final walletId) => (walletId, null),
      ToAddress(:final address) => (null, address),
    };
    return _created(
      fromLiquid
          ? _boltzCreateLiquidToBitcoinSwap(
              sendWalletId: sendWalletId,
              amountSat: amountSat,
              btcElectrum: btcElectrum,
              lbtcElectrum: lbtcElectrum,
              receiveWalletId: receiveWalletId,
              externalRecipientAddress: externalRecipientAddress,
            )
          : _boltzCreateBitcoinToLiquidSwap(
              sendWalletId: sendWalletId,
              amountSat: amountSat,
              btcElectrum: btcElectrum,
              lbtcElectrum: lbtcElectrum,
              receiveWalletId: receiveWalletId,
              externalRecipientAddress: externalRecipientAddress,
            ),
    );
  }, classify: classifySwapCreationFailure);

  Future<T> _created<T extends Swap>(Future<T> creation) async {
    final swap = await creation;
    swapsLog.fine('SWAPS: created type=${swap.type.name}');
    return swap;
  }

  @override
  Future<Result<SwapMasterKeyInfo?, SwapsFailure>> masterKeyInfo() =>
      _guard(() async {
        final fingerprint = await defaultBitcoinFingerprint();
        if (fingerprint == null) return null;
        return getSwapMasterKeyInfo(walletFingerprint: fingerprint);
      }, classify: _classifyMasterKeyFailure);

  @override
  Widget masterKeyView({
    required SwapMasterKeyInfo key,
    required TextStyle style,
    required Widget failure,
  }) => SwapMnemonicView(
    identity: (key.network, key.walletFingerprint, key.fingerprint),
    style: style,
    failure: failure,
    readWords: () => _guard(() async {
      final current = await _boltz.getSwapMasterKeyForWallet(
        walletFingerprint: key.walletFingerprint,
        environment: _environment,
      );
      if (current == null ||
          current.network != key.network ||
          current.fingerprint != key.fingerprint) {
        return null;
      }
      return current.mnemonic;
    }, classify: _classifyMasterKeyFailure),
  );

  @override
  Future<Result<void, SwapsFailure>> deleteMasterKey(
    SwapMasterKeyInfo key,
  ) async {
    if (key.network != _environment.name) {
      return const Err(SwapsMasterKeyUnavailableFailure());
    }
    final result = await _guard(
      () => _boltz.deleteConfirmedSwapMasterKey(
        walletFingerprint: key.walletFingerprint,
        keyFingerprint: key.fingerprint,
        environment: _environment,
      ),
      classify: _classifyMasterKeyFailure,
    );
    return switch (result) {
      Err(:final failure) => Err(failure),
      Ok(value: true) => const Ok(null),
      Ok(value: false) => const Err(SwapsMasterKeyUnavailableFailure()),
    };
  }

  static SwapsFailure _classifyMasterKeyFailure(Object error) =>
      switch (error) {
        SwapsException(message: 'Swap key network does not match its engine') =>
          const SwapsMasterKeyUnavailableFailure(
            'Swap key network does not match its engine',
          ),
        _ => const SwapsMasterKeyUnavailableFailure(),
      };

  // RESOLVE OPERATIONS — the watcher's verbs. Each resolves its own
  // address, estimates fees (floored at relay minimum, capped at half the
  // swap amount), tries the cooperative path first and falls back to the
  // script path, walks the app's electrum servers, and records the outcome.

  Future<Result<String, SwapsFailure>> claim(
    Swap swap, {
    bool scriptPathOnly = false,
    bool replaceRefused = false,
  }) async {
    final result = await _claim(
      swap,
      scriptPathOnly: scriptPathOnly,
      replaceRefused: replaceRefused,
    );
    if (result is Ok) _boltz.forgetServerLockup(swap.id);
    return result;
  }

  Future<Result<String, SwapsFailure>> _claim(
    Swap swap, {
    required bool scriptPathOnly,
    required bool replaceRefused,
  }) async {
    final clock = Stopwatch()..start();
    final stored = await getSwap(swapId: swap.id);
    final existing = switch (stored) {
      LnReceiveSwap(:final receiveTxid) => receiveTxid,
      ChainSwap(:final receiveTxid) => receiveTxid,
      LnSendSwap() => throw SwapsException(
        'submarine swap ${swap.id} is refunded or coop-signed, never claimed',
      ),
    };
    if (existing != null) return Ok(existing);
    if (swap is LnReceiveSwap && swap.wasDirectPayment) {
      // Paid directly on-chain via MRH — there is nothing to claim and no
      // claim txid to report; an empty-string "txid" would only mislead.
      throw SwapsException(
        'swap ${swap.id} was a direct payment — nothing to claim',
      );
    }

    // A stored claim is broadcast again before anything is signed: it may
    // already be out. One a node refuses while the lockup is unspent is
    // replaced: the lockup and the fee are read again and a new claim is
    // signed over it.
    var pending = replaceRefused
        ? null
        : switch (stored) {
            LnReceiveSwap(:final pendingClaim) => pendingClaim,
            ChainSwap(:final pendingClaim) => pendingClaim,
            LnSendSwap() => null,
          };
    String? newClaimAddress;
    if (pending == null) {
      switch (await _resolveClaimAddress(swap)) {
        case Ok(:final value):
          newClaimAddress = value;
        case Err(:final failure):
          return Err(failure);
      }
    }
    final claimOnLiquid = switch (swap) {
      LnReceiveSwap() => swap.type == SwapType.lightningToLiquid,
      ChainSwap() => swap.type == SwapType.bitcoinToLiquid,
      LnSendSwap() => false,
    };

    var broadcastRejected = false;
    var broadcastUnanswered = false;
    var connectedMs = 0;
    var feeMs = 0;
    var signedMs = 0;
    try {
      final txid = await _electrum.run(
        isLiquid: claimOnLiquid,
        environment: _environment,
        isTransient: _isServerFailure,
        operation: (connection) async {
          if (swap.type == SwapType.lightningToLiquid) {
            await _sendServerLockup(swap.id, connection);
          }
          connectedMs = clock.elapsedMilliseconds;
          feeMs = connectedMs;
          Future<PendingClaim> signNew(String claimAddress) async {
            // The claim fee quoted at creation is what the swap amount was
            // built around: a cross-chain payment promised its recipient an
            // exact amount, and only a claim paying exactly that fee delivers
            // it. So the quote is paid as it stands, on either path, when it
            // meets the relay minimum for the larger script-path claim.
            // When it only meets it for the cooperative claim it is paid as
            // a rate: exact when Boltz co-signs, and a script-path claim
            // pays for its own size. A quote under the relay minimum, one
            // more than twice or less than half the live rate (the
            // provider's word is not trusted that far, and a claim priced
            // for a much quieter network may not confirm), the user's own
            // retry and a claim that replaces a refused one all pay the
            // live rate, which falls to the relay minimum when no estimate
            // can be read.
            Future<boltz.TxFee> claimFeeRate() async {
              try {
                Future<int> size({required bool cooperative}) =>
                    getSwapClaimTxSize(
                      swapId: swap.id,
                      swapType: swap.type,
                      isCooperative: cooperative,
                      claimAddressForChainSwaps: swap is ChainSwap
                          ? claimAddress
                          : null,
                      electrum: connection,
                    );
                final quoted = swap.fees?.claimFee;
                final usesQuote =
                    !scriptPathOnly &&
                    !replaceRefused &&
                    quoted != null &&
                    quoted > 0;
                final cooperativeSizeOrError = usesQuote
                    ? size(cooperative: true).then<Object>(
                        (value) => value,
                        onError: (Object e, StackTrace stack) => (e, stack),
                      )
                    : null;
                final int scriptPathSize;
                try {
                  scriptPathSize = await size(cooperative: false);
                } catch (_) {
                  await cooperativeSizeOrError;
                  rethrow;
                }
                final amountSat = _amountSatOrNull(swap);
                final capBase = amountSat != null && amountSat > 0
                    ? amountSat
                    : swap.expectedOnchainAmountSat;
                final fees = await _resolveFees(
                  txSize: scriptPathSize,
                  isLiquid: claimOnLiquid,
                  amountSat: capBase,
                  relayMinimumFloor: true,
                );
                final liveRate = fees / scriptPathSize;
                if (quoted == null || cooperativeSizeOrError == null) {
                  return boltz.TxFee.relative(liveRate);
                }
                final cooperativeSize = switch (await cooperativeSizeOrError) {
                  final int measured => measured,
                  (final Object e, final StackTrace stack)
                      when e is SwapsFailure || e is Error =>
                    Error.throwWithStackTrace(e, stack),
                  _ => null,
                };
                if (cooperativeSize == null) {
                  return boltz.TxFee.relative(liveRate);
                }
                if (cooperativeSize <= 0) {
                  return boltz.TxFee.relative(liveRate);
                }
                final quotedRate = (quoted - 0.5) / cooperativeSize;
                if (quotedRate > liveRate * _quotedClaimRateCeiling ||
                    quotedRate * _quotedClaimRateCeiling < liveRate) {
                  return boltz.TxFee.relative(liveRate);
                }
                final relayRate = claimOnLiquid ? 0.1 : 1.0;
                if (quoted >= (scriptPathSize * relayRate).ceil()) {
                  return boltz.TxFee.absolute(BigInt.from(quoted));
                }
                if (quoted >= (cooperativeSize * relayRate).ceil()) {
                  return boltz.TxFee.relative(quotedRate);
                }
                return boltz.TxFee.relative(liveRate);
              } catch (e) {
                if (e is! SwapsFailure && !_isLockupNotVisible(e)) {
                  swapsLog.warning(
                    'SWAPS: live claim fee unavailable; claim retried later '
                    'op=claim_fee category=${swapDiagnosticCategory(e)}',
                  );
                }
                rethrow;
              }
            }

            final fee = await claimFeeRate();
            feeMs = clock.elapsedMilliseconds;
            final acceptZeroConf = (await _zeroConf()).accepts(
              isLiquid: claimOnLiquid,
            );
            unsubscribeFromSwaps([swap.id]);
            PendingClaim signed;
            if (scriptPathOnly) {
              // Zero-Boltz retry: cooperative signing requests Boltz's partial
              // signature, so go straight to the script path.
              signed = await _signClaim(
                swap,
                claimAddress: claimAddress,
                fee: fee,
                cooperate: false,
                acceptZeroConf: acceptZeroConf,
                electrum: connection,
              );
            } else {
              try {
                signed = await _signClaim(
                  swap,
                  claimAddress: claimAddress,
                  fee: fee,
                  cooperate: true,
                  acceptZeroConf: acceptZeroConf,
                  electrum: connection,
                );
              } catch (e) {
                if (e is SwapsFailure) rethrow;
                // The user's own server does not list the lockup yet: Boltz
                // was asked nothing. The next attempt reads it again.
                if (_isLockupNotVisible(e)) rethrow;
                swapsLog.severe(
                  'SWAPS: coop claim failed op=coop_claim '
                  'category=${swapDiagnosticCategory(e)}; trying script path',
                );
                signed = await _signClaim(
                  swap,
                  claimAddress: claimAddress,
                  fee: fee,
                  cooperate: false,
                  acceptZeroConf: acceptZeroConf,
                  electrum: connection,
                );
              }
            }
            return signed;
          }

          final claim = switch ((pending, newClaimAddress)) {
            (final PendingClaim stored, _) => stored,
            (null, final String address) => pending = await signNew(address),
            (null, null) => throw StateError('claim without an address'),
          };
          signedMs = clock.elapsedMilliseconds;
          final String txid;
          try {
            txid = await _broadcastPendingClaim(
              swap,
              claim,
              electrum: connection,
            );
          } catch (e) {
            if (_isBroadcastRejected(e)) {
              broadcastRejected = true;
              swapsLog.warning(
                'SWAPS: claim broadcast refused op=claim_broadcast '
                'category=${broadcastRefusalCategory(_errorMessage(e))}',
              );
            } else {
              broadcastUnanswered = true;
            }
            rethrow;
          }
          await _recordClaimed(swap, claim, txid);
          final totalMs = clock.elapsedMilliseconds;
          swapsLog.fine(
            'SWAPS: claim succeeded connect_ms=$connectedMs '
            'fee_ms=${feeMs - connectedMs} sign_ms=${signedMs - feeMs} '
            'broadcast_ms=${totalMs - signedMs} total_ms=$totalMs',
          );
          await swapsLog.flush();
          return txid;
        },
      );
      return Ok(txid);
    } catch (e) {
      final refused = broadcastRejected && !broadcastUnanswered
          ? pending
          : null;
      if (refused != null) {
        final out = await _claimIsOut(swap, refused);
        if (out == true) {
          await _recordClaimed(swap, refused, refused.txid);
          await swapsLog.flush();
          return Ok(refused.txid);
        }
        final settled = await _settleOnSpentLockup(stored, refused);
        if (settled != null) {
          await swapsLog.flush();
          return settled;
        }
        // Refused, not out and the lockup unspent: a new claim is signed
        // over this one right away. One that is refused as well stays for
        // the next attempt, which does the same.
        await _countRefusedClaim(swap.id);
        if (!replaceRefused) {
          await swapsLog.flush();
          return claim(
            swap,
            scriptPathOnly: scriptPathOnly,
            replaceRefused: true,
          );
        }
      }
      // Signing found the lockup spent in a block: a swap that owes its
      // claim is settled on what spent it, stored claim or not.
      if (e is BoltzApiException && e.failedWith(lockupSpentKinds)) {
        final owed = await getSwap(swapId: swap.id);
        final marked = switch (owed) {
          LnReceiveSwap(:final preimageSent) => preimageSent,
          ChainSwap(:final preimageSent) => preimageSent,
          LnSendSwap() => false,
        };
        final settled = marked ? await _settleOnSpentLockup(owed, null) : null;
        if (settled != null) {
          await swapsLog.flush();
          return settled;
        }
      }
      if (e is SwapsFailure) rethrow;
      if (_isLockupNotVisible(e)) {
        final unconfirmed =
            e is BoltzApiException &&
            e.failedWith(const {'LockupNotConfirmed'});
        final outcome = unconfirmed
            ? 'waits for the lockup to confirm'
            : 'found no lockup on electrum server';
        swapsLog.fine(
          'SWAPS: claim $outcome '
          'connect_ms=$connectedMs total_ms=${clock.elapsedMilliseconds}',
        );
        await swapsLog.flush();
        listen([swap.id]);
        return Err(
          unconfirmed
              ? const SwapsLockupNotVisibleFailure.awaitingConfirmation()
              : const SwapsLockupNotVisibleFailure(),
        );
      }
      // The script-path-only (zero-Boltz) retry must not fall back to the
      // outspend recovery or re-subscribe over the Boltz websocket, both of
      // which contact the Boltz API. Surface the failure.
      if (scriptPathOnly) {
        await swapsLog.flush();
        return _claimFailed(swap, e);
      }
      final recovered = await _recoverFromVerifiedOutspend(swap, isClaim: true);
      await swapsLog.flush();
      if (recovered != null) return Ok(recovered);
      listen([swap.id]);
      return _claimFailed(swap, e);
    }
  }

  /// Records [claim] as broadcast under [txid]: the write that puts the txid
  /// on the swap is the one that drops the stored claim.
  Future<void> _recordClaimed(
    Swap swap,
    PendingClaim claim,
    String txid,
  ) async {
    await updateSwapFields(
      swap.id,
      status: SwapStatus.completed,
      receiveTxid: txid,
      receiveAddress: claim.address,
      claimFee: claim.feeSat,
      completionTime: DateTime.now(),
    );
  }

  /// Whether [claim] is already out, judged through the user's own servers
  /// only: the receiving wallet holds it, or its chain knows its txid (the
  /// one evidence a claim paid to an outside address leaves). A node refuses
  /// a claim that already confirmed with the same words it uses for a lockup
  /// someone else spent.
  Future<bool?> _claimIsOut(Swap swap, PendingClaim claim) async {
    final (walletId, isLiquid) = switch (swap) {
      LnReceiveSwap(:final receiveWalletId) => (
        receiveWalletId,
        swap.type == SwapType.lightningToLiquid,
      ),
      ChainSwap(:final receiveWalletId) => (
        receiveWalletId,
        swap.type == SwapType.bitcoinToLiquid,
      ),
      LnSendSwap() => (null, false),
    };
    try {
      if (walletId != null) {
        for (final sync in [false, true]) {
          final txs = await _walletTxs(walletId, sync: sync);
          if (txs != null && txs.any((tx) => tx.txId == claim.txid)) {
            return true;
          }
        }
      }
      return await _lockupChain.isKnown(
        txid: claim.txid,
        signedTx: claim.txHex,
        isLiquid: isLiquid,
        environment: _environment,
      );
    } catch (e) {
      swapsLog.warning(
        'SWAPS: check of the stored claim failed '
        'op=claim_is_out category=${swapDiagnosticCategory(e)}',
      );
      return null;
    }
  }

  /// Settles a swap that owes its claim on what spends Boltz's lockup, as
  /// the user's own server lists it:
  /// - a confirmed spender that is [pending], or that the receiving wallet
  ///   holds, is our claim: the swap is recorded as claimed;
  /// - a confirmed spender that is neither means the lockup is gone: a
  ///   reverse swap fails, a chain swap turns to the refund of our lockup;
  /// - an unconfirmed spender, none at all, or any doubt (the read failed,
  ///   the wallet could not be synced, a claim never stored that paid an
  ///   outside address) settles nothing: null, and the swap stays claimable.
  Future<Result<String, SwapsFailure>?> _settleOnSpentLockup(
    Swap swap,
    PendingClaim? pending,
  ) async {
    final (walletId, claimOnLiquid) = switch (swap) {
      LnReceiveSwap(:final receiveWalletId) => (
        receiveWalletId,
        swap.type == SwapType.lightningToLiquid,
      ),
      ChainSwap(:final receiveWalletId) => (
        receiveWalletId,
        swap.type == SwapType.bitcoinToLiquid,
      ),
      LnSendSwap() => (null, false),
    };
    try {
      final spenders = await _electrum.run(
        isLiquid: claimOnLiquid,
        environment: _environment,
        isTransient: _isServerFailure,
        operation: (connection) async => _boltz.serverLockupSpenders(
          swapId: swap.id,
          swapType: swap.type,
          electrum: connection,
          counterpartyElectrum: swap is ChainSwap
              ? await _electrumConnection(isLiquid: !claimOnLiquid)
              : null,
        ),
      );
      final confirmed = {
        for (final spender in spenders)
          if (spender.confirmed) spender.txid,
      };
      if (confirmed.isEmpty) return null;
      if (pending != null && confirmed.contains(pending.txid)) {
        await _recordClaimed(swap, pending, pending.txid);
        return Ok(pending.txid);
      }
      if (walletId == null) {
        if (pending == null) return null;
      } else {
        final txs = await _walletTxs(walletId, sync: true);
        if (txs == null) return null;
        final ours = txs.where((tx) => confirmed.contains(tx.txId)).firstOrNull;
        if (ours != null) {
          await updateSwapFields(
            swap.id,
            status: SwapStatus.completed,
            receiveTxid: ours.txId,
            completionTime: DateTime.now(),
          );
          return Ok(ours.txId);
        }
      }
      final ownLockupLocked = switch (swap) {
        ChainSwap(:final sendTxid, :final refundTxid) =>
          sendTxid != null && refundTxid == null,
        _ => false,
      };
      await updateSwapFields(
        swap.id,
        status: ownLockupLocked ? SwapStatus.refundable : SwapStatus.failed,
        clearPendingClaim: true,
      );
      swapsLog.warning(
        'SWAPS: server lockup spent without our claim; swap ended '
        'op=settle_on_spent_lockup',
      );
      return const Err(SwapsServerLockupSpentFailure());
    } catch (e) {
      swapsLog.warning(
        'SWAPS: server lockup spenders not read op=settle_on_spent_lockup '
        'category=${swapDiagnosticCategory(e)}',
      );
      return null;
    }
  }

  /// Counts a stored claim a node refused. The claim stays in the row until
  /// a newly signed one is written over it; the count lives beside a stored
  /// claim only.
  Future<void> _countRefusedClaim(String swapId) async {
    try {
      await _mutate<void>(swapId, () async {
        final swap = (await _fetchModel(swapId))?.toEntity();
        final counted = switch (swap) {
          LnReceiveSwap(pendingClaim: _?) => swap.copyWith(
            refusedClaims: swap.refusedClaims + 1,
          ),
          ChainSwap(pendingClaim: _?) => swap.copyWith(
            refusedClaims: swap.refusedClaims + 1,
          ),
          _ => null,
        };
        if (counted == null) return;
        await _boltz.storage.store(SwapModel.fromEntity(counted));
      });
    } catch (e) {
      swapsLog.warning(
        'SWAPS: refused claim not counted '
        'op=count_refused_claim category=${swapDiagnosticCategory(e)}',
      );
    }
  }

  /// Broadcasts [claim] and answers its own txid. A server that answers
  /// another txid is a failed broadcast. A server that says it already holds
  /// the claim is believed only when the user's own wallet or chain server
  /// shows it; otherwise the claim stays stored and nothing is counted.
  Future<String> _broadcastPendingClaim(
    Swap swap,
    PendingClaim claim, {
    ElectrumConnection? electrum,
  }) async {
    final String answered;
    try {
      answered = await _broadcastSignedClaim(
        swap,
        claim.txHex,
        electrum: electrum,
      );
    } catch (e) {
      if (!_isAlreadyBroadcast(e)) rethrow;
      if (await _claimIsOut(swap, claim) == true) return claim.txid;
      throw SwapsException('the claim is reported known but is not seen');
    }
    if (answered != claim.txid) {
      throw SwapsException('the server answered another txid');
    }
    return claim.txid;
  }

  /// The server answered the broadcast with an error: its node refused the
  /// transaction, unlike a server that could not be reached.
  bool _isBroadcastRejected(Object error) =>
      error is BoltzApiException && error.failedWith(broadcastRejectedKinds);

  /// The node already holds the transaction, in its mempool or a block.
  bool _isAlreadyBroadcast(Object error) {
    final message = _errorMessage(error).toLowerCase();
    return message.contains('txn-already-in-mempool') ||
        message.contains('txn-already-known') ||
        message.contains('transaction already in block chain') ||
        message.contains('transaction outputs already in utxo set');
  }

  // A reached lockup timeout is the swap's state, not an outage: its text
  // must not read as a network failure further up.
  Result<String, SwapsFailure> _claimFailed(Swap swap, Object error) {
    final message = 'claim failed for ${swap.id}: ${_errorMessage(error)}';
    if (error is BoltzApiException && error.failedWith(lockupTimeoutKinds)) {
      return Err(SwapsUnexpectedFailure(message));
    }
    if (error is BoltzApiException &&
        error.failedWith(lockupUnderfundedKinds)) {
      return Err(
        SwapsInvalidLockupFailure(SwapLockupIssue.amountMismatch, message),
      );
    }
    throw SwapsException(message);
  }

  Future<Result<String, SwapsFailure>> refund(
    Swap swap, {
    bool scriptPathOnly = false,
  }) async {
    final stored = await getSwap(swapId: swap.id);
    final existing = switch (stored) {
      ChainSwap(:final refundTxid) => refundTxid,
      LnSendSwap(:final refundTxid) => refundTxid,
      LnReceiveSwap() => throw SwapsException(
        'reverse swap ${swap.id} is claimed, never refunded',
      ),
    };
    if (existing != null) return Ok(existing);

    final refundOnLiquid = switch (swap.type) {
      SwapType.liquidToBitcoin || SwapType.liquidToLightning => true,
      _ => false,
    };
    final sendWalletId = switch (swap) {
      ChainSwap() => swap.sendWalletId,
      LnSendSwap() => swap.sendWalletId,
      LnReceiveSwap() => null,
    };
    if (sendWalletId == null) {
      throw SwapsException('swap ${swap.id} has no wallet to refund into');
    }
    final knownAddress = switch (swap) {
      ChainSwap() => swap.refundAddress,
      LnSendSwap() => swap.refundAddress,
      LnReceiveSwap() => null,
    };
    final String refundAddress;
    if (knownAddress != null) {
      refundAddress = knownAddress;
    } else {
      switch (await _newAddressFor(sendWalletId)) {
        case Ok(:final value):
          refundAddress = value;
          await updateSwapFields(swap.id, refundAddress: value);
        case Err(:final failure):
          return Err(failure);
      }
    }

    try {
      final (txid, _) = await _electrum.run(
        isLiquid: refundOnLiquid,
        environment: _environment,
        isTransient: _isServerFailure,
        operation: (connection) => _attemptRefund(
          swap,
          refundAddress: refundAddress,
          isLiquid: refundOnLiquid,
          connection: connection,
          scriptPathOnly: scriptPathOnly,
        ),
      );
      return Ok(txid);
    } catch (e) {
      if (e is SwapsFailure) rethrow;
      // A non-final rejection means the timelock has not passed — nothing of
      // ours can be on-chain, so the outspend recovery must not get the
      // chance to match an unrelated spend. It is expected while a swap
      // waits out its timeout, so it is not reported as an error.
      if (_isNonFinalError(e)) {
        swapsLog.fine(
          'SWAPS: refund waits for its timelock op=refund category=timelock',
        );
        throw SwapsException(
          'refund for ${swap.id} is not yet final (timelock); retry later',
        );
      }
      if (_errorMessage(e).toLowerCase().contains('missingorspent')) {
        swapsLog.warning(
          'SWAPS: refund found the lockup already spent op=refund',
        );
      } else {
        swapsLog.severe(
          'SWAPS: refund failed op=refund category=${swapDiagnosticCategory(e)}',
        );
      }
      // The script-path-only (zero-Boltz) retry must not fall back to the
      // outspend recovery, which queries the Boltz API. Surface the failure.
      if (scriptPathOnly) {
        await swapsLog.flush();
        throw SwapsException(
          'refund failed for ${swap.id}: ${_errorMessage(e)}',
        );
      }
      final recovered = await _recoverFromVerifiedOutspend(
        swap,
        isClaim: false,
      );
      await swapsLog.flush();
      if (recovered != null) return Ok(recovered);
      throw SwapsException('refund failed for ${swap.id}: ${_errorMessage(e)}');
    }
  }

  Future<void> coopSign(Swap swap) async {
    if (swap is! LnSendSwap) return;
    try {
      final preimage =
          swap.preimage ?? await getSendSwapPreimage(swapId: swap.id);
      // The coop close MuSig-signs whatever transaction hash the server
      // hands us (a key-path sweep of OUR lockup), so the invoice must be
      // proven paid (preimage hashes to its payment hash) before we sign —
      // and before the preimage is stored as that proof. Refusing is
      // invisible to the user: an honest Boltz claims via the script path.
      final proven =
          preimage != null &&
          preimageMatchesInvoice(preimage: preimage, invoice: swap.invoice);
      if (proven && swap.preimage == null) {
        await updateSwapFields(swap.id, preimage: preimage);
      }
      if (!proven) {
        throw SwapsException(
          'not coop-signing ${swap.id}: server preimage '
          '${preimage == null ? 'missing' : 'does not hash to the invoice '
                    'payment hash'} — swap completes via transaction.claimed',
        );
      }
      if (swap.type == SwapType.bitcoinToLightning) {
        await coopSignBitcoinToLightningSwap(swapId: swap.id);
      } else {
        await coopSignLiquidToLightningSwap(swapId: swap.id);
      }
      unsubscribeFromSwaps([swap.id]);
      swapsLog.fine('SWAPS: coop close succeeded');
    } catch (e) {
      // Non-fatal: the swap still settles via the script path and the
      // transaction.claimed event.
      swapsLog.warning(
        'SWAPS: coop close skipped/failed op=coop_close '
        'category=${swapDiagnosticCategory(e)}',
      );
      rethrow;
    }
  }

  Future<(String, int)> _attemptRefund(
    Swap swap, {
    required String refundAddress,
    required bool isLiquid,
    required ElectrumConnection connection,
    bool scriptPathOnly = false,
  }) async {
    Future<String> broadcast({required bool cooperate, required int fees}) {
      switch (swap.type) {
        case SwapType.liquidToBitcoin:
          return refundLiquidToBitcoinSwap(
            swapId: swap.id,
            liquidRefundAddress: refundAddress,
            absoluteFees: fees,
            cooperate: cooperate,
            electrum: connection,
          );
        case SwapType.bitcoinToLiquid:
          return refundBitcoinToLiquidSwap(
            swapId: swap.id,
            bitcoinRefundAddress: refundAddress,
            absoluteFees: fees,
            cooperate: cooperate,
            electrum: connection,
          );
        case SwapType.liquidToLightning:
          return refundLiquidToLightningSwap(
            swapId: swap.id,
            liquidAddress: refundAddress,
            absoluteFees: fees,
            cooperate: cooperate,
            electrum: connection,
          );
        case SwapType.bitcoinToLightning:
          return refundBitcoinToLightningSwap(
            swapId: swap.id,
            bitcoinAddress: refundAddress,
            absoluteFees: fees,
            cooperate: cooperate,
            electrum: connection,
          );
        case SwapType.lightningToBitcoin:
        case SwapType.lightningToLiquid:
          throw SwapsException('reverse swap has no refund');
      }
    }

    Future<int> feesFor({required bool cooperative}) async => _resolveFees(
      txSize: await getSwapRefundTxSize(
        swapId: swap.id,
        swapType: swap.type,
        isCooperative: cooperative,
        refundAddressForChainSwaps: swap is ChainSwap ? refundAddress : null,
        electrum: connection,
      ),
      isLiquid: isLiquid,
      amountSat: _amountSatOrNull(swap),
    );

    String txid;
    int fees;
    if (scriptPathOnly) {
      // Zero-Boltz retry: go straight to the script path. Cooperative sizing
      // and signing both round-trip the Boltz API, so they are skipped.
      fees = await feesFor(cooperative: false);
      swapsLog.fine('SWAPS: script-path-only refund starting');
      txid = await broadcast(cooperate: false, fees: fees);
    } else {
      try {
        fees = await feesFor(cooperative: true);
        swapsLog.fine('SWAPS: cooperative refund starting');
        txid = await broadcast(cooperate: true, fees: fees);
      } catch (e) {
        if (e is SwapsFailure) rethrow;
        swapsLog.severe(
          'SWAPS: coop refund failed op=coop_refund '
          'category=${swapDiagnosticCategory(e)}; trying script path (Boltz-free)',
        );
        fees = await feesFor(cooperative: false);
        swapsLog.fine('SWAPS: script-path refund starting');
        txid = await broadcast(cooperate: false, fees: fees);
      }
    }
    await updateSwapFields(
      swap.id,
      status: SwapStatus.refunded,
      refundTxid: txid,
      refundAddress: refundAddress,
      refundFee: fees,
      completionTime: DateTime.now(),
    );
    swapsLog.fine('SWAPS: refund succeeded');
    await swapsLog.flush();
    return (txid, fees);
  }

  Future<Result<String, SwapsFailure>> _resolveClaimAddress(Swap swap) async {
    final String walletId;
    switch (swap) {
      case LnReceiveSwap():
        final existing = swap.receiveAddress;
        if (existing != null) return Ok(existing);
        walletId = swap.receiveWalletId;
      case ChainSwap():
        final existing = swap.receiveAddress;
        if (existing != null) {
          final uri = Uri.tryParse(existing);
          if (uri != null && uri.scheme.isNotEmpty && uri.path.isNotEmpty) {
            // bip21-style stored destination (bitcoin:/liquidnetwork:...).
            return Ok(uri.path);
          }
          return Ok(existing);
        }
        final receiveWalletId = swap.receiveWalletId;
        if (receiveWalletId == null) {
          throw SwapsException(
            'chain swap ${swap.id} has neither a receive wallet nor a '
            'receive address',
          );
        }
        walletId = receiveWalletId;
      case LnSendSwap():
        throw SwapsException('submarine swaps have no claim address');
    }
    final result = await _newAddressFor(walletId);
    if (result case Ok(:final value)) {
      await updateSwapFields(swap.id, receiveAddress: value);
    }
    return result;
  }

  /// Live fee, floored at the relay minimum (a lower fee cannot broadcast)
  /// and capped at half the swap amount (an automatic action must never burn
  /// the swap on fees). Fee-API outage falls back to the floor itself.
  /// How far from the live rate, above or below, a provider's quoted claim
  /// fee may sit and still be paid; past it the quote is ignored.
  static const _quotedClaimRateCeiling = 2;

  Future<int> _resolveFees({
    required int txSize,
    required bool isLiquid,
    int? amountSat,
    bool relayMinimumFloor = false,
  }) async {
    final floor = !isLiquid
        ? txSize
        : relayMinimumFloor
        ? (txSize * 0.1).ceil()
        : (txSize * 0.11).ceil() + 1;
    int fees;
    try {
      final live = await _fastestFee(
        txSize: txSize,
        isLiquid: isLiquid,
        environment: _environment,
      );
      fees = live > floor ? live : floor;
    } catch (e) {
      swapsLog.warning(
        'SWAPS: fee estimation unavailable op=fee_estimate '
        'category=${swapDiagnosticCategory(e)} '
        '— using relay floor',
      );
      fees = floor;
    }
    if (amountSat != null && amountSat > 0) {
      final cap = amountSat ~/ 2;
      if (fees > cap && cap >= floor) fees = cap;
    }
    return fees;
  }

  Future<PendingClaim> _signClaim(
    Swap swap, {
    required String claimAddress,
    required boltz.TxFee fee,
    required bool cooperate,
    required bool acceptZeroConf,
    ElectrumConnection? electrum,
  }) {
    switch (swap.type) {
      case SwapType.lightningToBitcoin:
        return _claimLightningToBitcoinSwap(
          swapId: swap.id,
          fee: fee,
          bitcoinAddress: claimAddress,
          cooperate: cooperate,
          acceptZeroConf: acceptZeroConf,
          electrum: electrum,
        );
      case SwapType.lightningToLiquid:
        return _claimLightningToLiquidSwap(
          swapId: swap.id,
          fee: fee,
          liquidAddress: claimAddress,
          cooperate: cooperate,
          acceptZeroConf: acceptZeroConf,
          electrum: electrum,
        );
      case SwapType.bitcoinToLiquid:
        return _claimBitcoinToLiquidSwap(
          swapId: swap.id,
          fee: fee,
          liquidClaimAddress: claimAddress,
          cooperate: cooperate,
          acceptZeroConf: acceptZeroConf,
          electrum: electrum,
        );
      case SwapType.liquidToBitcoin:
        return _claimLiquidToBitcoinSwap(
          swapId: swap.id,
          fee: fee,
          bitcoinClaimAddress: claimAddress,
          cooperate: cooperate,
          acceptZeroConf: acceptZeroConf,
          electrum: electrum,
        );
      case SwapType.bitcoinToLightning:
      case SwapType.liquidToLightning:
        throw SwapsException('submarine swaps have no claim transaction');
    }
  }

  /// Hands the lockup Boltz reported to the user's own chain server, so the
  /// claim need not wait for that server to hear of it. Best effort: the
  /// claim still finds and checks the lockup on that server as before, and a
  /// transaction the server refuses or already holds changes nothing. A
  /// server that cannot be reached fails the attempt here, so the next
  /// server is tried without waiting out a second timeout.
  Future<void> _sendServerLockup(
    String swapId,
    ElectrumConnection connection,
  ) async {
    final hex = _boltz.serverLockupHex(swapId);
    if (hex == null) return;
    try {
      await _boltz.relayServerLockup(
        swapId: swapId,
        lockupHex: hex,
        electrum: connection,
      );
    } catch (e) {
      if (e is Error || e is SwapsFailure) rethrow;
      if (!_isBroadcastRejected(e) && _isServerFailure(e)) rethrow;
      if (!_isAlreadyBroadcast(e)) {
        swapsLog.fine(
          'SWAPS: server lockup not sent op=send_server_lockup '
          'category=${swapDiagnosticCategory(e)}',
        );
      }
    }
  }

  /// Broadcasts a stored signed claim through the user's own server.
  Future<String> _broadcastSignedClaim(
    Swap swap,
    String txHex, {
    ElectrumConnection? electrum,
  }) {
    _requireEffectAdmission();
    return switch (swap.type) {
      SwapType.lightningToBitcoin => _boltz.broadcastBtcLnSwap(
        swapId: swap.id,
        signedTxHex: txHex,
        broadcastViaBoltz: false,
        electrum: electrum,
      ),
      SwapType.lightningToLiquid => _boltz.broadcastLbtcLnSwap(
        swapId: swap.id,
        signedTxHex: txHex,
        broadcastViaBoltz: false,
        electrum: electrum,
      ),
      SwapType.bitcoinToLiquid ||
      SwapType.liquidToBitcoin => _boltz.broadcastChainSwapClaim(
        swapId: swap.id,
        signedTxHex: txHex,
        broadcastViaBoltz: false,
        electrum: electrum,
      ),
      SwapType.bitcoinToLightning || SwapType.liquidToLightning =>
        throw SwapsException('submarine swaps have no claim transaction'),
    };
  }

  int? _amountSatOrNull(Swap swap) {
    try {
      return swap.amountSat;
    } catch (_) {
      return null;
    }
  }

  /// After a failed broadcast: is the relevant lockup already spent by a tx
  /// that actually PAID us? Only an incoming transaction of the wallet the
  /// funds must land in settles the swap — a spend of the lockup's change
  /// output by our own wallet, or Boltz spending its own side, must never.
  /// Fail closed: no verified candidate leaves the swap actionable.
  Future<String?> _recoverFromVerifiedOutspend(
    Swap swap, {
    required bool isClaim,
  }) async {
    try {
      final walletId = switch (swap) {
        ChainSwap() => isClaim ? swap.receiveWalletId : swap.sendWalletId,
        LnReceiveSwap() => swap.receiveWalletId,
        LnSendSwap() => swap.sendWalletId,
      };
      if (walletId == null) return null;

      final isLiquid = switch (swap) {
        ChainSwap() =>
          isClaim
              ? swap.type == SwapType.bitcoinToLiquid
              : swap.type == SwapType.liquidToBitcoin,
        LnReceiveSwap() => swap.type == SwapType.lightningToLiquid,
        LnSendSwap() => swap.type == SwapType.liquidToLightning,
      };
      if (await _electrum.usesCustomServers(
        isLiquid: isLiquid,
        environment: _environment,
      )) {
        swapsLog.fine('SWAPS: outspend lookup skipped — custom electrum');
        return null;
      }
      final network = swapNetwork(_environment, isLiquid: isLiquid);
      final direction = swap is ChainSwap
          ? (swap.type == SwapType.liquidToBitcoin
                ? outspend.SwapDirection.liquidToBitcoin
                : outspend.SwapDirection.bitcoinToLiquid)
          : null;

      final outspends = await checkLockupOutspends(
        swapId: swap.id,
        swapType: swap.type,
        network: network,
        swapDirection: direction,
        isClaim: isClaim,
      );
      if (outspends.isEmpty) {
        swapsLog.fine('SWAPS: lockup outputs unspent — still actionable');
        return null;
      }

      for (final candidate in outspends) {
        final txid = candidate.txid;
        if (txid == null) continue;
        final tx = await _walletTx(txid, walletId: walletId);
        if (tx == null) continue;
        if (!tx.isIncoming) {
          swapsLog.fine('SWAPS: outspend spender is not incoming — ignoring');
          continue;
        }
        // A txid already recorded on ANOTHER swap row can never be this
        // swap's settlement — rejects a backend replaying a historical
        // claim/refund of ours as evidence for a different swap.
        final recordedOn = await _swapRecordingTxid(txid, except: swap.id);
        if (recordedOn != null) {
          swapsLog.warning(
            'SWAPS: outspend spender already belongs to another swap — ignoring',
          );
          continue;
        }
        // Refund side: OUR lockup txid is locally known (we broadcast it),
        // so the candidate must actually spend it. The claim side cannot be
        // bound this way — the server's lockup txid only comes from the
        // server itself.
        final lockupTxid = switch (swap) {
          LnSendSwap(:final sendTxid) => sendTxid,
          ChainSwap(:final sendTxid) => sendTxid,
          LnReceiveSwap() => null,
        };
        if (!isClaim &&
            lockupTxid != null &&
            tx.spendsTxIds.isNotEmpty &&
            !tx.spendsTxIds.contains(lockupTxid)) {
          swapsLog.warning(
            'SWAPS: outspend spender does not spend lockup — ignoring',
          );
          continue;
        }
        swapsLog.fine(
          'SWAPS: ${isClaim ? 'claim' : 'refund'} already on-chain '
          '(verified incoming) — settling',
        );
        await updateSwapFields(
          swap.id,
          status: isClaim ? SwapStatus.completed : SwapStatus.refunded,
          receiveTxid: isClaim ? txid : null,
          refundTxid: isClaim ? null : txid,
          completionTime: candidate.timestamp ?? DateTime.now(),
        );
        return txid;
      }
      swapsLog.warning(
        'SWAPS: lockup spent but none is an incoming tx of our wallet '
        '— NOT settling',
      );
      return null;
    } catch (e) {
      swapsLog.severe(
        'SWAPS: outspend check failed op=outspend_check '
        'category=${swapDiagnosticCategory(e)}',
      );
      return null;
    }
  }

  // The lockup is read through the user's own Electrum server, before
  // anything is asked of Boltz, so a typed kind here never carries text
  // Boltz wrote. For PreimageSent the kind is the script-path claim's.
  bool _isLockupNotVisible(Object error) =>
      error is BoltzApiException &&
      error.failedWith(const {'LockupNotVisible', 'LockupNotConfirmed'});

  // Broadcast rejections still come back as Electrum text, worded
  // differently by each implementation. Misrouting fails safe in both
  // directions: an unmatched non-final error skips outspend recovery and
  // retries later; an unmatched server failure just skips the extra server
  // walk.

  bool _isNonFinalError(Object error) {
    final message = _errorMessage(error).toLowerCase();
    return message.contains('non-final') ||
        message.contains('non_final') ||
        message.contains('nonfinal') ||
        message.contains('non-bip68-final') ||
        message.contains('locktime');
  }

  bool _isServerFailure(Object error) {
    final message = _errorMessage(error).toLowerCase();
    if (_isNonFinalError(error)) return false;
    if (error is BoltzApiException &&
        error.failedWith({...lockupTimeoutKinds, ...lockupUnderfundedKinds})) {
      return false;
    }
    if (message.contains('missingorspent')) return false;
    return message.contains('timed out') ||
        message.contains('timeout') ||
        message.contains('connection') ||
        message.contains('refused') ||
        message.contains('lookup') ||
        message.contains('electrum') ||
        message.contains('socket');
  }

  String _errorMessage(Object error) => switch (error) {
    boltz.BoltzError(:final message) => message,
    BoltzApiException(:final message) => message,
    _ => error.toString(),
  };

  /// Binds (or first derives) the swap master key so restore/rescue can run.
  /// Every 6.13 build shipped with the key never bound — restore threw
  /// unconditionally; the engine now self-ensures instead of trusting a
  /// startup hook that can be refactored away.
  Future<void> _ensureMasterKey() async {
    // Readiness is checked before asking the key source: deriving reads the
    // wallet seed, which must only happen on the one first derivation, never
    // on every create/restore/rescue.
    final fingerprint = await defaultBitcoinFingerprint();
    if (fingerprint != null &&
        await swapMasterKeyReady(walletFingerprint: fingerprint)) {
      return;
    }
    final key = await _swapMasterKeySource(environment: _environment);
    if (key == null) {
      throw SwapsException(
        'no default bitcoin wallet seed available to derive the swap '
        'master key (watch-only or hardware-only wallet)',
      );
    }
    if (await swapMasterKeyReady(walletFingerprint: key.walletFingerprint)) {
      return;
    }
    await storeSwapMasterKey(key);
    swapsLog.fine('SWAPS: swap master key stored');
  }

  Future<List<RestoredSwap>> _restore() async {
    await _ensureMasterKey();
    return restoreSwaps(environment: _environment);
  }

  Future<Swap> _rescue(
    RestoredSwap restored, {
    required String walletId,
    int? confirmedLockupSat,
  }) async {
    if (restored.environment != _environment) {
      throw SwapsException('Restored swap belongs to another network');
    }
    final wallets = await _wallets(environment: _environment);
    final selected = wallets.where((w) => w.id == walletId).firstOrNull;
    if (selected == null || selected.isLiquid != restored.actsOnLiquid) {
      throw SwapsException(
        'rescue wallet is not on the '
        '${restored.actsOnLiquid ? 'Liquid' : 'Bitcoin'} side of this swap',
      );
    }
    await _ensureMasterKey();
    final btcElectrumUrl = await _electrumUrl(isLiquid: false);
    final lbtcElectrumUrl = await _electrumUrl(isLiquid: true);

    String? defaultIdForLiquid(bool wantLiquid) {
      for (final w in wallets) {
        if (w.isDefault && w.isLiquid == wantLiquid) return w.id;
      }
      return null;
    }

    String sendWalletId;
    String? receiveWalletId;
    switch (restored.kind) {
      case RestoredSwapKind.lightningReceive:
        receiveWalletId = walletId;
        sendWalletId = walletId;
      case RestoredSwapKind.lightningSend:
        sendWalletId = walletId;
        receiveWalletId = null;
      case RestoredSwapKind.crossChain:
        if (restored.isRefundAction) {
          sendWalletId = walletId;
          receiveWalletId = null;
        } else {
          receiveWalletId = walletId;
          sendWalletId =
              defaultIdForLiquid(restored.fromAsset == 'L-BTC') ??
              (throw SwapsException(
                'no default ${restored.fromAsset} wallet for the refund side',
              ));
        }
    }
    swapsLog.fine('SWAPS: rescuing swap kind=${restored.kind.name}');
    return rescueSwap(
      restored: restored,
      sendWalletId: sendWalletId,
      receiveWalletId: receiveWalletId,
      btcElectrumUrl: btcElectrumUrl,
      lbtcElectrumUrl: lbtcElectrumUrl,
      confirmedLockupSat: confirmedLockupSat,
    );
  }

  /// Re-verifies recorded settlements against the wallet that should have
  /// been paid and reopens the ones that never were: false chain completions
  /// as claimable (Boltz reported claiming our lockup, so it holds the
  /// preimage and Boltz's own lockup is ours to claim before its timeout),
  /// false reverse completions as claimable (MRH direct payments excepted),
  /// false refunds as refundable (broadcast accepted but the tx vanished —
  /// withheld or evicted).
  /// Cache-first: the wallet is only force-synced when the recorded txid is
  /// MISSING from the cached view, so the common all-good launch does no
  /// network work per swap.
  Future<void> _verifyCompletions() async {
    try {
      final swaps = await getAllSwaps();
      for (final swap in swaps) {
        // (txid that proves the settlement, wallet it must have paid,
        // status to reopen as, whether the failed proof was a claim)
        final (
          String? proofTxid,
          String? walletId,
          SwapStatus reopenAs,
          bool isClaim,
        ) = switch ((swap, swap.status)) {
          (
            ChainSwap(
              :final refundTxid,
              :final sendTxid,
              :final receiveTxid,
              :final receiveWalletId,
            ),
            SwapStatus.completed,
          )
              when refundTxid == null && sendTxid != null =>
            (receiveTxid, receiveWalletId, SwapStatus.claimable, true),
          (
            LnReceiveSwap(
              :final wasDirectPayment,
              :final receiveTxid,
              :final receiveWalletId,
            ),
            SwapStatus.completed,
          )
              when !wasDirectPayment =>
            (receiveTxid, receiveWalletId, SwapStatus.claimable, true),
          (
            ChainSwap(:final refundTxid, :final sendTxid, :final sendWalletId),
            SwapStatus.refunded,
          )
              when sendTxid != null =>
            (refundTxid, sendWalletId, SwapStatus.refundable, false),
          (
            LnSendSwap(:final refundTxid, :final sendTxid, :final sendWalletId),
            SwapStatus.refunded,
          )
              when sendTxid != null =>
            (refundTxid, sendWalletId, SwapStatus.refundable, false),
          _ => (null, null, SwapStatus.completed, false),
        };
        if (reopenAs == SwapStatus.completed) continue;
        // A settlement recorded moments ago may not be visible to electrum
        // yet — never judge it on this launch; the next one will.
        final completedAt = swap.completionTime;
        if (completedAt != null &&
            DateTime.now().difference(completedAt) <
                const Duration(minutes: 10)) {
          continue;
        }
        if (proofTxid == null) {
          if (swap is! ChainSwap || swap.status != SwapStatus.completed) {
            continue; // reverse: the watcher re-claims
          }
          swapsLog.warning(
            'SWAPS: completed with funds locked and no txid recorded '
            '— reopening as ${reopenAs.name}',
          );
          await updateSwapFields(swap.id, status: reopenAs);
          continue;
        }
        if (walletId == null) continue;
        try {
          var txs = await _walletTxs(walletId);
          if (txs == null || txs.any((tx) => tx.txId == proofTxid)) continue;
          // Missing from cache: force one fresh sync before judging.
          // Retraction requires a successful refresh.
          txs = await _walletTxs(walletId, sync: true);
          if (txs == null || txs.isEmpty) continue;
          if (txs.any((tx) => tx.txId == proofTxid)) continue;
          swapsLog.warning(
            'SWAPS: ${swap.status.name} but recorded '
            '${isClaim ? 'claim' : 'refund'} not in wallet '
            '— retracting and reopening as ${reopenAs.name}',
          );
          // claimFee 0 = "no trustworthy stored fee": a vanished claim means
          // the pinned creation-time fee failed (possibly evicted), so the
          // re-claim estimates live instead of repeating it.
          await updateSwapFields(
            swap.id,
            status: reopenAs,
            clearReceiveTxid: isClaim,
            clearRefundTxid: !isClaim,
            claimFee: isClaim ? 0 : null,
          );
        } catch (e) {
          swapsLog.warning(
            'SWAPS: verify failed op=verify_completion '
            'category=${swapDiagnosticCategory(e)}',
          );
        }
      }
      await swapsLog.flush();
    } catch (e) {
      swapsLog.warning(
        'SWAPS: verifyCompletions failed op=verify_completions '
        'category=${swapDiagnosticCategory(e)}',
      );
    }
  }
}

/// A rescued swap written over [existing]: what the row already recorded
/// (txids, addresses, a pending lockup, a settled status, a claim still owed
/// because the preimage may be out) is kept; the rescue only fills the rest.
@visibleForTesting
SwapModel mergeRescuedSwap(SwapModel existing, SwapModel rescued) => switch ((
  existing,
  rescued,
)) {
  (final ChainSwapModel e, final ChainSwapModel r) => r.copyWith(
    status: e.receiveTxid != null || e.refundTxid != null || e.preimageSent
        ? e.status
        : r.status,
    sendTxid: e.sendTxid ?? r.sendTxid,
    receiveTxid: e.receiveTxid,
    refundTxid: e.refundTxid,
    receiveAddress: e.receiveAddress ?? r.receiveAddress,
    refundAddress: e.refundAddress ?? r.refundAddress,
    pendingLockupTx: e.pendingLockupTx,
    pendingLockupTxid: e.pendingLockupTxid,
    preimageSent: e.preimageSent,
    pendingClaimTx: e.pendingClaimTx,
    pendingClaimTxid: e.pendingClaimTxid,
    pendingClaimFee: e.pendingClaimFee,
    pendingClaimAddress: e.pendingClaimAddress,
    pendingClaimFailedBroadcasts: e.pendingClaimFailedBroadcasts,
    completionTime: e.completionTime,
    expectedOnchainAmount: e.expectedOnchainAmount ?? r.expectedOnchainAmount,
    receiveWalletId: e.receiveWalletId ?? r.receiveWalletId,
    boltzFees: e.boltzFees ?? r.boltzFees,
    lockupFees: e.lockupFees ?? r.lockupFees,
    claimFees: e.claimFees ?? r.claimFees,
    refundFees: e.refundFees ?? r.refundFees,
    serverNetworkFees: e.serverNetworkFees ?? r.serverNetworkFees,
  ),
  (final LnSendSwapModel e, final LnSendSwapModel r) => r.copyWith(
    status: e.refundTxid != null ? e.status : r.status,
    sendTxid: e.sendTxid ?? r.sendTxid,
    refundTxid: e.refundTxid,
    refundAddress: e.refundAddress ?? r.refundAddress,
    preimage: e.preimage ?? r.preimage,
    pendingLockupTx: e.pendingLockupTx,
    pendingLockupTxid: e.pendingLockupTxid,
    completionTime: e.completionTime,
    boltzFees: e.boltzFees ?? r.boltzFees,
    lockupFees: e.lockupFees ?? r.lockupFees,
    claimFees: e.claimFees ?? r.claimFees,
    refundFees: e.refundFees ?? r.refundFees,
  ),
  (final LnReceiveSwapModel e, final LnReceiveSwapModel r) => r.copyWith(
    status: e.receiveTxid != null || e.preimageSent ? e.status : r.status,
    receiveTxid: e.receiveTxid,
    receiveAddress: e.receiveAddress ?? r.receiveAddress,
    wasDirectPayment: e.wasDirectPayment,
    preimageSent: e.preimageSent,
    pendingClaimTx: e.pendingClaimTx,
    pendingClaimTxid: e.pendingClaimTxid,
    pendingClaimFee: e.pendingClaimFee,
    pendingClaimAddress: e.pendingClaimAddress,
    pendingClaimFailedBroadcasts: e.pendingClaimFailedBroadcasts,
    completionTime: e.completionTime,
    expectedOnchainAmount: e.expectedOnchainAmount ?? r.expectedOnchainAmount,
    boltzFees: e.boltzFees ?? r.boltzFees,
    lockupFees: e.lockupFees ?? r.lockupFees,
    claimFees: e.claimFees ?? r.claimFees,
  ),
  _ => rescued,
};

@visibleForTesting
String rescuedSwapBlob({
  required String? stored,
  required String restored,
  required int? confirmedLockupSat,
}) {
  final amount = _expectedAmountOf(stored) ?? confirmedLockupSat;
  if (amount == null) return restored;
  final swap = jsonDecode(restored) as Map<String, dynamic>;
  swap['expected_onchain_amount'] = amount;
  return jsonEncode(swap);
}

int? _expectedAmountOf(String? blob) {
  if (blob == null) return null;
  try {
    if (jsonDecode(blob) case {'expected_onchain_amount': final int amount}) {
      return amount;
    }
  } on FormatException {
    return null;
  }
  return null;
}
