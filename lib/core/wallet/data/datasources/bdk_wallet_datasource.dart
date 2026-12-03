import 'dart:async';
import 'dart:math';

import 'package:bb_mobile/core/errors/bull_exception.dart';
import 'package:bb_mobile/core/fees/domain/fees_entity.dart';
import 'package:bb_mobile/core/utils/address_script_conversions.dart';
import 'package:bb_mobile/core/utils/generic_extensions.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:bb_mobile/core/wallet/data/datasources/bdk_electrum_cache.dart';
import 'package:bb_mobile/core/wallet/data/datasources/bdk_facade.dart';
import 'package:bb_mobile/core/wallet/data/models/balance_model.dart';
import 'package:bb_mobile/core/wallet/data/models/transaction_input_model.dart';
import 'package:bb_mobile/core/wallet/data/models/transaction_output_model.dart';
import 'package:bb_mobile/core/wallet/data/models/wallet_model.dart';
import 'package:bb_mobile/core/wallet/data/models/wallet_transaction_model.dart';
import 'package:bb_mobile/core/wallet/data/models/wallet_utxo_model.dart';
import 'package:bb_mobile/core/electrum/domain/value_objects/electrum_connection.dart';
import 'package:bb_mobile/core/wallet/domain/entities/wallet.dart';
import 'package:bb_mobile/core/wallet/domain/insufficient_funds_exception.dart';
import 'package:bb_mobile/core/wallet/domain/no_spendable_utxo_exception.dart';
import 'package:bb_mobile/core/wallet/domain/transaction_signature_status.dart';
import 'package:bull_sdk/bdk.dart' as bdk;
import 'package:bull_sdk/bull_sdk.dart' as bull_sdk;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:primitives/primitives.dart' show Outpoint;

extension NetworkX on Network {
  bdk.Network get bdkNetwork {
    switch (this) {
      case Network.bitcoinMainnet:
        return bdk.Network.bitcoin;
      case Network.bitcoinTestnet:
        return bdk.Network.testnet;
      default:
        throw UnsupportedBdkNetworkException('$name is not supported by BDK');
    }
  }
}

extension BdkNetworkX on bdk.Network {
  Network get network {
    if (this == bdk.Network.bitcoin) {
      return Network.bitcoinMainnet;
    } else {
      return Network.bitcoinTestnet;
    }
  }
}

class BdkWalletDatasource {
  @visibleForTesting
  final Map<String, int> syncExecutions = {};
  final Map<String, Future<void>> _activeSyncs;
  final Set<String> _deletingWallets = {};
  final StreamController<String> _walletSyncStartedController;
  final StreamController<String> _walletSyncFinishedController;

  BdkWalletDatasource()
    : _activeSyncs = {},
      _walletSyncStartedController = StreamController<String>.broadcast(),
      _walletSyncFinishedController = StreamController<String>.broadcast();

  Stream<String> get walletSyncStartedStream =>
      _walletSyncStartedController.stream;

  Stream<String> get walletSyncFinishedStream =>
      _walletSyncFinishedController.stream;

  bool isWalletSyncing({String? walletId}) => walletId == null
      ? _activeSyncs.isNotEmpty
      : _activeSyncs.containsKey(walletId);

  Future<BalanceModel> getBalance({required WalletModel wallet}) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    final balanceInfo = bdkWallet.balance();

    final balance = BalanceModel(
      confirmedSat: BigInt.from(balanceInfo.confirmed.toSat()),
      immatureSat: BigInt.from(balanceInfo.immature.toSat()),
      trustedPendingSat: BigInt.from(balanceInfo.trustedPending.toSat()),
      untrustedPendingSat: BigInt.from(balanceInfo.untrustedPending.toSat()),
      spendableSat: BigInt.from(balanceInfo.trustedSpendable.toSat()),
      totalSat: BigInt.from(balanceInfo.total.toSat()),
    );

    return balance;
  }

  Future<void> sync({
    required WalletModel wallet,
    required ElectrumConnection electrumServer,
  }) {
    if (_deletingWallets.contains(wallet.id)) {
      return Future.error(StateError('Wallet deletion in progress'));
    }
    // putIfAbsent ensures only one sync starts for each wallet ID,
    //  all others await the same Future.
    // TODO: if needed, add these debugPrint to a filterable logger.debug
    // TODO: to avoid spamming the terminal with recurring prints
    // debugPrint('Sync requested for wallet: ${wallet.id}');
    return _activeSyncs.putIfAbsent(wallet.id, () async {
      try {
        // debugPrint('New sync started for wallet: ${wallet.id}');
        // Notify that the wallet is syncing through a stream for other
        // parts of the app to listen to so they can show a syncing indicator
        _walletSyncStartedController.add(wallet.id);

        // Increment the sync execution count for this wallet for testing purposes
        syncExecutions.update(wallet.id, (v) => v + 1, ifAbsent: () => 1);

        await compute(
          _performFullScan,
          _SyncParams(
            walletId: wallet.id,
            externalDescriptor:
                (wallet as PublicBdkWalletModel).externalDescriptor,
            internalDescriptor: wallet.internalDescriptor,
            isTestnet: wallet.isTestnet,
            electrumUrl: electrumServer.url,
            electrumSocks5: electrumServer.socks5,
            electrumStopGap: electrumServer.stopGap,
            electrumTimeout: electrumServer.effectiveTimeout,
            electrumRetry: electrumServer.retry,
            electrumValidateDomain: electrumServer.validateDomain,
            walletHexId: wallet.hexId,
            rootIsolateToken: ServicesBinding.rootIsolateToken!,
          ),
        );
        //debugPrint('Sync completed for wallet: ${wallet.id} with server ${electrumServer.url}',);
      } catch (e) {
        // debugPrint('Sync error for wallet ${wallet.id} with server ${electrumServer.url}: $e');
        rethrow;
      } finally {
        // Notify that the wallet has been synced through a stream for other
        // parts of the app to listen to
        _walletSyncFinishedController.add(wallet.id);
        // Remove the sync so future syncs can be triggered
        // Do not await this, as it is not necessary and can cause deadlocks
        // since it returns the Future from the map.
        // ignore: unawaited_futures
        _activeSyncs.remove(wallet.id);
      }
    });
  }

  Future<bool> isMine(
    Uint8List scriptBytes, {
    required WalletModel wallet,
    bdk.Wallet? bdkWallet,
  }) async {
    final w = bdkWallet ?? await BdkFacade.createWallet(wallet);
    return w.isMine(script: bdk.Script(rawOutputScript: scriptBytes));
  }

  /// Returns a synchronous `isMine` check bound to a pre-loaded bdk wallet.
  Future<bool Function(Uint8List)> createIsMineChecker({
    required WalletModel wallet,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    return (Uint8List scriptBytes) =>
        bdkWallet.isMine(script: bdk.Script(rawOutputScript: scriptBytes));
  }

  /// Returns a synchronous outpoint-ownership check bound to a pre-loaded bdk
  /// wallet.
  ///
  /// Built from `listOutput()`, not `listUnspent()` or `getUtxo()`: those only
  /// know the wallet's *unspent* outputs, so an output we owned and already
  /// spent would answer "not mine". Answering over the full set leaves the
  /// caller no gap to reason about. The set is a snapshot of the local index at
  /// creation time — cheap, no network — so bind it per operation rather than
  /// caching it across syncs.
  Future<bool Function(Outpoint)> createOutpointIsMineChecker({
    required WalletModel wallet,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    final owned = <Outpoint>{
      for (final output in bdkWallet.listOutput())
        (txId: output.outpoint.txid.toString(), vout: output.outpoint.vout),
    };
    return owned.contains;
  }

  /// Returns a synchronous PSBT signer bound to a pre-loaded private bdk
  /// wallet. Uses the same sign options as [signPsbt] — in particular
  /// `allowAllSighashes: false`, since this signs the wallet's contribution
  /// to an externally-supplied transaction (a payjoin proposal).
  Future<String Function(String)> createPsbtSigner({
    required PrivateBdkWalletModel wallet,
  }) async {
    final bdkWallet = await BdkFacade.createPrivateWallet(wallet);
    return (String psbtBase64) {
      final psbt = bdk.Psbt(psbtBase64: psbtBase64);
      // Unlike signPsbt (the sender signing a complete transaction, where a
      // non-finalized result is a genuine anomaly), this signs only the
      // receiver's own contributed input into a multi-party payjoin
      // proposal — the sender's inputs are still unsigned at this point by
      // protocol design, so bdk's whole-PSBT finalization check is always
      // false here. Don't log it: it isn't an error, and logging it on every
      // successful payjoin would read like one.
      bdkWallet.sign(
        psbt: psbt,
        signOptions: bdk.SignOptions(
          trustWitnessUtxo: true,
          assumeHeight: null,
          allowAllSighashes: false,
          tryFinalize: true,
          signWithTapInternalKey: false,
          allowGrinding: true,
        ),
      );
      return psbt.serialize();
    };
  }

  Future<bool> isAddressMine(
    String address, {
    required WalletModel wallet,
    bdk.Wallet? bdkWallet,
  }) async {
    final w = bdkWallet ?? await BdkFacade.createWallet(wallet);
    final bdkAddress = bdk.Address(
      address: address,
      network: wallet.isTestnet ? bdk.Network.testnet : bdk.Network.bitcoin,
    );
    return w.isMine(script: bdkAddress.scriptPubkey());
  }

  Future<String> buildPsbt({
    required String address,
    required NetworkFee networkFee,
    int? amountSat,
    List<({String txId, int vout})>? unspendable,
    bool? drain,
    List<WalletUtxoModel>? selected,
    bool replaceByFee = true,
    required WalletModel wallet,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    bdk.TxBuilder txBuilder;

    // Get the scriptPubkey from the address
    final bdkAddress = bdk.Address(
      address: address,
      network: wallet.isTestnet ? bdk.Network.testnet : bdk.Network.bitcoin,
    );
    final script = bdkAddress.scriptPubkey();

    // Check if the transaction is a drain transaction
    if (drain == true) {
      txBuilder = bdk.TxBuilder().drainWallet().drainTo(script: script);
    } else {
      if (amountSat == null) {
        throw ArgumentError('amountSat is required');
      }
      txBuilder = bdk.TxBuilder().addRecipient(
        script: script,
        amount: bdk.Amount.fromSat(satoshi: amountSat),
      );
    }

    if (selected != null && selected.isNotEmpty) {
      final selectableOutPoints = selected
          .map(
            (utxo) => bdk.OutPoint(
              txid: bdk.Txid.fromString(hex: utxo.txId),
              vout: utxo.vout,
            ),
          )
          .toList();
      // bdk_dart's TxBuilder is immutable — every method returns a NEW
      // builder instance rather than mutating in place. Discarding the
      // return value (as this call did before) silently drops the manual
      // UTXO selection and leaves BDK to pick inputs automatically.
      txBuilder = txBuilder.addUtxos(outpoints: selectableOutPoints);
      txBuilder = txBuilder.manuallySelectedOnly();
    }

    // bdk_dart always has RBF (nSequence = 0xFFFFFFFD) enabled by default,
    // so we set the sequence to 0xFFFFFFFE if replaceByFee is explicitly set to false to disable RBF.
    // Same immutable-builder pitfall as addUtxos above — must reassign.
    if (!replaceByFee) {
      txBuilder = txBuilder.setExactSequence(nsequence: 0xFFFFFFFE);
    }

    switch (networkFee) {
      case AbsoluteFee(:final sats):
        txBuilder = txBuilder.feeAbsolute(
          feeAmount: bdk.Amount.fromSat(satoshi: sats),
        );
      case RelativeFee(:final satPerKwu):
        // sat/kwu is BDK's native u64 unit, so this is a zero-rounding
        // pass-through. Using fromSatPerVb would force an int sat/vByte
        // and silently drop fractional rates (the bug fixed in #2133).
        txBuilder = txBuilder.feeRate(
          feeRate: bdk.FeeRate.fromSatPerKwu(satKwu: satPerKwu),
        );
    }

    // Make sure utxos that are unspendable are not used
    final unspendableOutPoints = unspendable
        ?.map(
          (input) => bdk.OutPoint(
            txid: bdk.Txid.fromString(hex: input.txId),
            vout: input.vout,
          ),
        )
        .toList();

    // TODO: MOVE THIS TO THE TRANSACTION REPOSITORY, the repository should check the unspendable and spendable inputs
    // and build the transaction accordingly or return an error
    if (unspendableOutPoints != null && unspendableOutPoints.isNotEmpty) {
      // Check if there are unspents that are not in the unspendable set so a
      // transaction can be built. Compare by (txId, vout) value, NOT by
      // bdk.OutPoint identity: OutPoint/Txid are opaque Rust handles with no
      // `==` override, so a freshly-built OutPoint never equals listUnspent's.
      // Set.contains on the objects would always miss, leaving the all-frozen
      // case undetected (BDK would then fail with "insufficient funds" instead
      // of NoSpendableUtxoException).
      final unspents = bdkWallet.listUnspent();
      final unspendableKeys = unspendable!
          .map((o) => '${o.txId}:${o.vout}')
          .toSet();
      final spendableUtxos = unspents.where((utxo) {
        final key = '${utxo.outpoint.txid}:${utxo.outpoint.vout}';
        return !unspendableKeys.contains(key);
      }).toList();

      if (spendableUtxos.isEmpty) {
        throw NoSpendableUtxoException('All unspents are unspendable');
      }

      txBuilder = txBuilder.unspendable(unspendable: unspendableOutPoints);
    }

    // Finish the transaction building process
    final bdk.Psbt psbt;
    try {
      psbt = txBuilder.finish(wallet: bdkWallet);
    } on bdk.InsufficientFundsCreateTxException catch (e) {
      // Mapped here so callers don't depend on a BDK type.
      throw InsufficientFundsException(e.toString());
    } on bdk.CoinSelectionCreateTxException catch (e) {
      // The same situation reported through a different variant: BDK raises
      // this one when the selection can't cover the outputs plus the fee,
      // which is what hand-picked coins hit.
      throw InsufficientFundsException(e.errorMessage);
    }

    return psbt.serialize();
  }

  Future<int> decodeTxSize(String psbtString) async {
    final psbt = bdk.Psbt(psbtBase64: psbtString);
    final size = psbt.extractTx().vsize();
    return size.toInt();
  }

  Future<int> getFeeAmount(String psbtString) async {
    final psbt = bdk.Psbt(psbtBase64: psbtString);
    final fee = psbt.fee();
    return fee;
  }

  Future<int> getAmountSentToAddress(
    String psbtString,
    String address, {
    required bool isTestnet,
  }) async {
    final psbt = bdk.Psbt(psbtBase64: psbtString);
    final tx = psbt.extractTx();
    final outputs = tx.output();
    int totalAmount = 0;
    for (final output in outputs) {
      final scriptPubkey = output.scriptPubkey;
      final outputAddress = bdk.Address.fromScript(
        script: bdk.Script(rawOutputScript: scriptPubkey.toBytes()),
        network: isTestnet ? bdk.Network.testnet : bdk.Network.bitcoin,
      );
      if (outputAddress.toString() == address) {
        totalAmount += output.value.toSat();
      }
    }
    return totalAmount;
  }
  // 25000 - 988

  Future<String> signPsbt(
    String unsignedPsbt, {
    required PrivateBdkWalletModel wallet,
  }) async {
    final psbt = bdk.Psbt(psbtBase64: unsignedPsbt);
    final bdkWallet = await BdkFacade.createPrivateWallet(wallet);

    final isFinalized = bdkWallet.sign(
      psbt: psbt,
      signOptions: bdk.SignOptions(
        trustWitnessUtxo: true,
        assumeHeight: null,
        allowAllSighashes: false,
        tryFinalize: true,
        signWithTapInternalKey: false,
        allowGrinding: true,
      ),
    );
    if (!isFinalized) {
      log.info('Signed PSBT is not finalized');
    } else {
      log.info('Signed PSBT is finalized');
    }

    return psbt.serialize();
  }

  Future<List<WalletUtxoModel>> getUtxos({required WalletModel wallet}) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    final unspent = bdkWallet.listUnspent();
    // Chain tip read once from the already-synced wallet (no extra network
    // calls); reused for every utxo's confirmation count.
    final tip = bdkWallet.latestCheckpoint().height;
    final utxos = await Future.wait(
      unspent.map((unspent) async {
        final address =
            await AddressScriptConversions.bitcoinAddressFromScriptPubkey(
              unspent.txout.scriptPubkey.toBytes(),
              isTestnet: wallet.isTestnet,
            );
        // Confirmation count from the utxo's chain position (mirrors the
        // handling in getTransactions); unconfirmed utxos report 0.
        final chainPosition = unspent.chainPosition;
        final confirmedHeight = chainPosition is bdk.ConfirmedChainPosition
            ? chainPosition.confirmationBlockTime.blockId.height
            : null;
        final confirmations = confirmationsFromTip(
          tip: tip,
          height: confirmedHeight,
        );
        return WalletUtxoModel.bitcoin(
          txId: unspent.outpoint.txid.toString(),
          vout: unspent.outpoint.vout,
          amountSat: BigInt.from(unspent.txout.value.toSat()),
          scriptPubkey: unspent.txout.scriptPubkey.toBytes(),
          // Since it's a BDK utxo, the address should not be null
          // but we return an empty string in case it is for some reason
          address: address ?? '',
          isExternalKeyChain: unspent.keychain == bdk.KeychainKind.external_,
          confirmations: confirmations,
        );
      }),
    );
    return utxos;
  }

  Future<List<WalletTransactionModel>> getTransactions({
    required WalletModel wallet,
    String? toAddress,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);

    final transactions = bdkWallet.transactions();

    final allTransactionOutputs = await _getAllOutputsOfTransactions(
      transactions,
      wallet: wallet,
      bdkWallet: bdkWallet,
    );

    // Map the transactions to WalletTransactionModel
    final List<WalletTransactionModel?> walletTxs = await Future.wait(
      transactions.map((tx) async {
        final (inputs, outputs) = (
          tx.transaction.input(),
          tx.transaction.output(),
        );

        if (toAddress != null && toAddress.isNotEmpty) {
          // Filter transactions by address by returning null for non-matching transactions
          // and then removing null values from the list with whereType at the end of the method
          final matches = await Future.any(
            outputs.map((output) async {
              final address =
                  await AddressScriptConversions.bitcoinAddressFromScriptPubkey(
                    output.scriptPubkey.toBytes(),
                    isTestnet: wallet.isTestnet,
                  );
              if (address == null) return false;
              return address == toAddress;
            }),
          ).catchError((_) => false);

          if (!matches) return null;
        }

        // Map inputs and outputs to their respective models
        final inputModels = inputs.asMap().entries.map((entry) {
          final input = entry.value;
          final vin = entry.key;
          final previousOutput = input.previousOutput;
          final output = allTransactionOutputs.firstWhereOrNull(
            (output) =>
                output.txId == previousOutput.txid.toString() &&
                output.vout == previousOutput.vout,
          );

          return TransactionInputModel.bitcoin(
            txId: tx.transaction.computeTxid().toString(),
            vin: vin,
            isOwn: output?.isOwn ?? false,
            scriptSig: input.scriptSig.toBytes(),
            previousTxId: previousOutput.txid.toString(),
            previousTxVout: previousOutput.vout,
          );
        }).toList();
        final outputModels = allTransactionOutputs
            .where(
              (output) =>
                  output.txId == tx.transaction.computeTxid().toString(),
            )
            .toList();

        // Check if all inputs and outputs are owned by the wallet itself
        final isToSelf =
            inputModels.every((input) => input.isOwn) &&
            outputModels.every((output) => output.isOwn);

        final sentAndReceived = bdkWallet.sentAndReceived(tx: tx.transaction);
        final received = sentAndReceived.received.toSat();
        final sent = sentAndReceived.sent.toSat();
        final fee = bdkWallet.calculateFee(tx: tx.transaction).toSat();
        final chainPosition = tx.chainPosition;
        int? confirmationTime;
        if (chainPosition is bdk.ConfirmedChainPosition) {
          final blockTime = chainPosition.confirmationBlockTime;

          confirmationTime = blockTime.confirmationTime;
        }

        final isIncoming = received > sent;
        final netAmountSat = _netAmountSatOf(
          isToSelf: isToSelf,
          isIncoming: isIncoming,
          outputs: outputModels,
          sent: sent,
          received: received,
          fee: fee,
        );

        return WalletTransactionModel(
          txId: tx.transaction.computeTxid().toString(),
          isIncoming: isIncoming,
          amountSat: netAmountSat.toInt(),
          feeSat: fee.toInt(),
          vsize: tx.transaction.vsize().toInt(),
          confirmationTimestamp: confirmationTime,
          isToSelf: isToSelf,
          inputs: inputModels,
          outputs: outputModels,
          isLiquid: false,
          isTestnet: wallet.isTestnet,
          isRbf: tx.transaction.isExplicitlyRbf(),
        );
      }),
    );

    return walletTxs.whereType<WalletTransactionModel>().toList();
  }

  /// The id of the wallet transaction that spends every one of [outpoints],
  /// or null. Reads only bdk's raw inputs, without mapping any transaction.
  ///
  /// While one of them is still a wallet utxo nothing spends them, which
  /// `getUtxo()` answers without walking the history.
  Future<String?> findTransactionSpending({
    required WalletModel wallet,
    required Set<Outpoint> outpoints,
  }) async {
    if (outpoints.isEmpty) return null;
    final bdkWallet = await BdkFacade.createWallet(wallet);
    for (final outpoint in outpoints) {
      final utxo = bdkWallet.getUtxo(
        op: bdk.OutPoint(
          txid: bdk.Txid.fromString(hex: outpoint.txId),
          vout: outpoint.vout,
        ),
      );
      if (utxo != null) return null;
    }
    for (final tx in bdkWallet.transactions()) {
      final spent = {
        for (final input in tx.transaction.input())
          (
            txId: input.previousOutput.txid.toString(),
            vout: input.previousOutput.vout,
          ),
      };
      if (spent.containsAll(outpoints)) {
        return tx.transaction.computeTxid().toString();
      }
    }
    return null;
  }

  Future<({String address, int index})> getNewAddress({
    required WalletModel wallet,
    bool isChange = false,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    final addressInfo = bdkWallet.revealNextAddress(
      keychain: isChange
          ? bdk.KeychainKind.internal
          : bdk.KeychainKind.external_,
    );

    // Persist the revealed address to avoid address reuse
    await BdkFacade.saveWallet(bdkWallet, wallet.hexId);

    final index = addressInfo.index;
    final address = addressInfo.address.toString();

    return (index: index, address: address);
  }

  Future<({String address, int index})> getLastRevealedAddressOrNew({
    required WalletModel wallet,
    bool isChange = false,
  }) async {
    final lastRevealedAddressIndex = await getLastRevealedAddressIndex(
      wallet: wallet,
      isChange: isChange,
    );

    if (lastRevealedAddressIndex < 0) {
      // No address has been revealed yet, so we get a new one
      return getNewAddress(wallet: wallet, isChange: isChange);
    }

    final address = await getAddressByIndex(
      lastRevealedAddressIndex,
      wallet: wallet,
    );

    if (await isAddressUsed(address, wallet: wallet)) {
      // If the last revealed address has been used,
      //  we need to get a new one to avoid address reuse
      return getNewAddress(wallet: wallet, isChange: isChange);
    }

    return (index: lastRevealedAddressIndex, address: address);
  }

  // This can return -1 if no address has been revealed yet.
  // This should be handled accordingly by the caller.
  Future<int> getLastRevealedAddressIndex({
    required WalletModel wallet,
    bool isChange = false,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    final nextAddress = bdkWallet.revealNextAddress(
      keychain: isChange
          ? bdk.KeychainKind.internal
          : bdk.KeychainKind.external_,
    );

    final index =
        nextAddress.index -
        1; // Subtract 1 to get the last revealed address index

    return index;
  }

  Future<String> getAddressByIndex(
    int index, {
    required WalletModel wallet,
    isChange = false,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    final addressInfo = bdkWallet.peekAddress(
      keychain: isChange
          ? bdk.KeychainKind.internal
          : bdk.KeychainKind.external_,
      index: index,
    );

    final address = addressInfo.address.toString();

    return address;
  }

  Future<bool> isAddressUsed(
    String address, {
    required WalletModel wallet,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    final transactions = bdkWallet.transactions();

    // TODO: Use future.wait to parallelize the loop and improve performance
    for (final tx in transactions) {
      final txOutputs = tx.transaction.output();

      for (final output in txOutputs) {
        final generatedAddress =
            await AddressScriptConversions.bitcoinAddressFromScriptPubkey(
              output.scriptPubkey.toBytes(),
              isTestnet: wallet.isTestnet,
            );
        if (generatedAddress == null) continue;
        if (generatedAddress == address) {
          return true;
        }
      }
    }

    return false;
  }

  Future<Map<String, BigInt>> getAddressBalancesSat({
    required WalletModel wallet,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    final utxos = bdkWallet.listUnspent();
    final addressBalances = <String, BigInt>{};

    for (final utxo in utxos) {
      final utxoAddress =
          await AddressScriptConversions.bitcoinAddressFromScriptPubkey(
            utxo.txout.scriptPubkey.toBytes(),
            isTestnet: wallet.isTestnet,
          );
      if (utxoAddress == null) continue;

      addressBalances[utxoAddress] =
          (addressBalances[utxoAddress] ?? BigInt.zero) +
          BigInt.from(utxo.txout.value.toSat());
    }

    return addressBalances;
  }

  /// The amount to show for a transaction, from this wallet's point of view.
  static int _netAmountSatOf({
    required bool isToSelf,
    required bool isIncoming,
    required List<BitcoinTransactionOutputModel> outputs,
    required int sent,
    required int received,
    required int fee,
  }) {
    if (isToSelf) {
      // `sent` is the whole utxo we spent, not what we paid: coin selection
      // spends whole utxos and hands the rest back as change.
      final toDestination = outputs
          .where((output) => !output.isChange)
          .fold(0, (sum, output) => sum + (output.value?.toInt() ?? 0));
      // Nothing paid out — a consolidation. The fee is the only balance change.
      return toDestination > 0 ? toDestination : fee;
    }

    // The sender paid the fee, so it never left this balance.
    if (isIncoming) return received - sent;

    // We paid the fee, so take it off to leave what reached the recipient.
    return sent - received - fee;
  }

  Future<List<BitcoinTransactionOutputModel>> _getAllOutputsOfTransactions(
    List<bdk.CanonicalTx> transactions, {
    required WalletModel wallet,
    required bdk.Wallet bdkWallet,
  }) async {
    // Our own change outputs, by outpoint. In a send-to-self every output is
    // ours, so only the keychain separates the recipient from the change.
    // `listOutput()` covers spent outputs too, and hits no network.
    final changeOutpoints = <Outpoint>{
      for (final output in bdkWallet.listOutput())
        if (output.keychain == bdk.KeychainKind.internal)
          (txId: output.outpoint.txid.toString(), vout: output.outpoint.vout),
    };

    final listOfOutputs = await Future.wait(
      transactions.map((tx) async {
        final outputs = tx.transaction.output();
        final models = await Future.wait(
          outputs.asMap().entries.map((outputEntry) async {
            final vout = outputEntry.key;
            final output = outputEntry.value;
            final txId = tx.transaction.computeTxid().toString();
            final scriptPubkeyBytes = output.scriptPubkey.toBytes();
            final address =
                await AddressScriptConversions.bitcoinAddressFromScriptPubkey(
                  output.scriptPubkey.toBytes(),
                  isTestnet: wallet.isTestnet,
                );

            return TransactionOutputModel.bitcoin(
              txId: txId,
              vout: vout,
              isOwn: await isMine(
                scriptPubkeyBytes,
                wallet: wallet,
                bdkWallet: bdkWallet,
              ),
              value: BigInt.from(output.value.toSat()),
              scriptPubkey: scriptPubkeyBytes,
              address: address,
              isChange: changeOutpoints.contains((txId: txId, vout: vout)),
            );
          }),
        );
        return models;
      }),
    );

    final allOutputs = listOfOutputs.expand((i) => i).toList();
    return allOutputs.whereType<BitcoinTransactionOutputModel>().toList();
  }

  Future<Set<Outpoint>> transactionInputs(
    String txid, {
    required WalletModel wallet,
  }) async {
    final native = await BdkFacade.createWallet(wallet);
    try {
      final original = native.getTx(txid: bdk.Txid.fromString(hex: txid));
      if (original == null) throw StateError('Missing original transaction');
      return {
        for (final input in original.transaction.input())
          (
            txId: input.previousOutput.txid.toString(),
            vout: input.previousOutput.vout,
          ),
      };
    } finally {
      native.dispose();
    }
  }

  Future<String> createUnsignedReplaceByFeePsbt({
    required Set<Outpoint> excluded,
    required String txid,
    required RelativeFee feeRate,
    required WalletModel wallet,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    for (final input in excluded) {
      bdkWallet.lockOutpoint(
        outpoint: bdk.OutPoint(
          txid: bdk.Txid.fromString(hex: input.txId),
          vout: input.vout,
        ),
      );
    }
    // BumpFeeTxBuilder is rate-only by BDK design (BIP-125 requires a
    // higher rate, not absolute, to replace). We hit it with sat/kwu so
    // sub-1 sat/vByte bumps survive without precision loss.
    final tx = bdk.BumpFeeTxBuilder(
      txid: bdk.Txid.fromString(hex: txid),
      feeRate: bdk.FeeRate.fromSatPerKwu(satKwu: feeRate.satPerKwu),
    );
    final psbt = tx.finish(wallet: bdkWallet);
    return psbt.serialize();
  }

  /// Guard for GHSA-6jp4-8v48-cc5v: the Electrum server is trusted for
  /// mempool transactions, so a malicious one can swallow a broadcast and
  /// plant a conflicting copy with redirected outputs and forged signatures.
  /// SIGHASH_ALL signatures commit to the outputs, so verifying the
  /// wallet-owned inputs' signatures against the transaction as stored
  /// authenticates the outputs before a replacement is built from them.
  /// Inputs whose prevout is unknown to the wallet (e.g. a payjoin
  /// counterparty's) cannot be judged and are skipped; at least one owned
  /// input must verify. The SDK verifier requires every signature to be
  /// ECDSA with SIGHASH_ALL — the only flag this wallet produces — so a
  /// signature that doesn't commit to the outputs never passes. Sound for
  /// legacy and segwit v0 only: taproot (BIP341) signatures commit to every
  /// prevout, so the skip-unresolvable-inputs loop below must be revisited
  /// before a bip86 script type ships.
  ///
  /// A transaction (or prevout) missing from the store is
  /// [TransactionSignatureStatus.unverifiable], not proof of manipulation —
  /// callers must still refuse to build on it. The SDK's Malformed variant
  /// is never an attacker signal: it only covers caller-side errors
  /// (undeserializable bytes, empty input list, out-of-bounds index), all
  /// impossible here since the bytes and indexes come from the stored
  /// transaction itself; a bad or misencoded signature reports as
  /// InvalidSignatures.
  Future<TransactionSignatureStatus> verifyTransactionInputSignatures({
    required String txid,
    required WalletModel wallet,
  }) async {
    final bdkWallet = await BdkFacade.createWallet(wallet);
    final canonicalTx = bdkWallet.getTx(txid: bdk.Txid.fromString(hex: txid));
    if (canonicalTx == null) return TransactionSignatureStatus.unverifiable;
    final tx = canonicalTx.transaction;
    final inputs = tx.input();
    final inputsToVerify = <bull_sdk.TxInputToVerify>[];
    for (var index = 0; index < inputs.length; index++) {
      final outpoint = inputs[index].previousOutput;
      final parentTx = bdkWallet.getTx(txid: outpoint.txid);
      if (parentTx == null) continue;
      final parentOutputs = parentTx.transaction.output();
      if (outpoint.vout >= parentOutputs.length) {
        return TransactionSignatureStatus.unverifiable;
      }
      final prevout = parentOutputs[outpoint.vout];
      if (!bdkWallet.isMine(script: prevout.scriptPubkey)) continue;
      inputsToVerify.add(
        bull_sdk.TxInputToVerify(
          inputIndex: index,
          prevoutScriptPubkey: prevout.scriptPubkey.toBytes(),
          prevoutValueSat: BigInt.from(prevout.value.toSat()),
        ),
      );
    }
    if (inputsToVerify.isEmpty) return TransactionSignatureStatus.unverifiable;
    final verification = await bull_sdk.verifyTxInputSignatures(
      txBytes: tx.serialize(),
      inputs: inputsToVerify,
    );
    return switch (verification) {
      bull_sdk.TxSignatureVerification_Valid() =>
        TransactionSignatureStatus.valid,
      bull_sdk.TxSignatureVerification_InvalidSignatures() =>
        TransactionSignatureStatus.invalid,
      bull_sdk.TxSignatureVerification_Malformed() =>
        TransactionSignatureStatus.unverifiable,
    };
  }

  Future<void> delete({required WalletModel wallet}) async {
    if (!_deletingWallets.add(wallet.id)) {
      throw StateError('Wallet deletion in progress');
    }
    try {
      try {
        await _activeSyncs[wallet.id];
      } catch (_) {
        // A failed sync must not prevent an explicit deletion.
      }
      await BdkFacade.delete(wallet);
      log.fine('Deleted wallet ${wallet.id} BDK database');
    } finally {
      _deletingWallets.remove(wallet.id);
    }
  }

  Future<({BigInt satoshis, int transactions})> dryScan({
    required List<int> entropy,
    required String passphrase,
    required ScriptType scriptType,
    required bool isTestnet,
    required ElectrumConnection electrumServer,
  }) {
    return compute(
      _performDryScan,
      _DryScanParams(
        entropy: entropy,
        passphrase: passphrase,
        scriptType: scriptType,
        isTestnet: isTestnet,
        electrumUrl: electrumServer.url,
        electrumSocks5: electrumServer.socks5,
        electrumStopGap: electrumServer.stopGap,
        electrumTimeout: electrumServer.effectiveTimeout,
        electrumRetry: electrumServer.retry,
        electrumValidateDomain: electrumServer.validateDomain,
        rootIsolateToken: ServicesBinding.rootIsolateToken!,
      ),
    );
  }
}

// Top-level function for isolate execution
class _SyncParams {
  final String walletId;
  final String externalDescriptor;
  final String internalDescriptor;
  final bool isTestnet;
  final String electrumUrl;
  final String? electrumSocks5;
  final int electrumStopGap;
  final int electrumTimeout;
  final int electrumRetry;
  final bool electrumValidateDomain;
  final String walletHexId;
  final RootIsolateToken rootIsolateToken;

  _SyncParams({
    required this.walletId,
    required this.externalDescriptor,
    required this.internalDescriptor,
    required this.isTestnet,
    required this.electrumUrl,
    required this.electrumSocks5,
    required this.electrumStopGap,
    required this.electrumTimeout,
    required this.electrumRetry,
    required this.electrumValidateDomain,
    required this.walletHexId,
    required this.rootIsolateToken,
  });
}

Future<void> _performFullScan(_SyncParams params) async {
  final watch = Stopwatch()..start();
  // Initialize the binary messenger for platform channel access in isolate
  // Needed for things like getting the database path from BdkFacade which
  // uses path_provider under the hood
  BackgroundIsolateBinaryMessenger.ensureInitialized(params.rootIsolateToken);

  // Recreate wallet model in the isolate
  final wallet = WalletModel.publicBdk(
    id: params.walletId,
    externalDescriptor: params.externalDescriptor,
    internalDescriptor: params.internalDescriptor,
    isTestnet: params.isTestnet,
  );

  final bdkWallet = await BdkFacade.createWallet(wallet);
  bdk.ElectrumClient? blockchain;
  BdkElectrumCache? cache;
  try {
    blockchain = _createElectrumClient(
      url: params.electrumUrl,
      socks5: params.electrumSocks5,
      timeout: params.electrumTimeout,
      retry: params.electrumRetry,
      validateDomain: params.electrumValidateDomain,
    );
    cache = await BdkFacade.openElectrumCache(params.walletHexId);
    final prefill = cache?.prefill(blockchain, bdkWallet);
    final builder = bdkWallet.startFullScan();
    try {
      final scanRequest = builder.build();
      try {
        final update = blockchain.fullScan(
          request: scanRequest,
          stopGap: params.electrumStopGap,
          batchSize: _batchSizeFor(params.electrumStopGap),
          fetchPrevTxouts: true,
        );
        try {
          bdkWallet.applyUpdate(update: update);
        } finally {
          update.dispose();
        }
      } finally {
        scanRequest.dispose();
      }
    } finally {
      builder.dispose();
    }
    await BdkFacade.saveWallet(bdkWallet, params.walletHexId);
    final parents = cache?.rememberParents(blockchain, bdkWallet);
    log.fine(
      'Bitcoin full scan finished elapsed_ms=${watch.elapsedMilliseconds} '
      '${BdkElectrumCache.describe(opened: cache != null, prefill: prefill, parents: parents)}',
    );
  } catch (e, st) {
    log.warning(
      'full_scan failed for wallet ${params.walletId}',
      error: e,
      trace: st,
    );
    rethrow;
  } finally {
    cache?.close();
    blockchain?.dispose();
    bdkWallet.dispose();
  }
}

class FailedToSignPsbtException extends BullException {
  FailedToSignPsbtException(super.message);
}

class UnsupportedBdkNetworkException extends BullException {
  UnsupportedBdkNetworkException(super.message);
}

/// Confirmation count for an output confirmed at [height], given the current
/// chain [tip]. A `null` height (unconfirmed) returns 0; the result is clamped
/// to 0 to guard a reorg / mid-sync window where `tip < height` (D2).
int confirmationsFromTip({required int tip, required int? height}) {
  if (height == null) return 0;
  return max(0, tip - height + 1);
}

class _DryScanParams {
  final List<int> entropy;
  final String passphrase;
  final ScriptType scriptType;
  final bool isTestnet;
  final String electrumUrl;
  final String? electrumSocks5;
  final int electrumStopGap;
  final int electrumTimeout;
  final int electrumRetry;
  final bool electrumValidateDomain;
  final RootIsolateToken rootIsolateToken;

  _DryScanParams({
    required this.entropy,
    required this.passphrase,
    required this.scriptType,
    required this.isTestnet,
    required this.electrumUrl,
    required this.electrumSocks5,
    required this.electrumStopGap,
    required this.electrumTimeout,
    required this.electrumRetry,
    required this.electrumValidateDomain,
    required this.rootIsolateToken,
  });
}

Future<({BigInt satoshis, int transactions})> _performDryScan(
  _DryScanParams params,
) async {
  BackgroundIsolateBinaryMessenger.ensureInitialized(params.rootIsolateToken);

  final bdkNetwork = params.isTestnet
      ? bdk.Network.testnet
      : bdk.Network.bitcoin;
  final bdkNetworkKind = params.isTestnet
      ? bdk.NetworkKind.test
      : bdk.NetworkKind.main;

  final bdkMnemonic = bdk.Mnemonic.fromEntropy(
    entropy: Uint8List.fromList(params.entropy),
  );

  final descriptorSecretKey = bdk.DescriptorSecretKey(
    networkKind: bdkNetworkKind,
    mnemonic: bdkMnemonic,
    password: params.passphrase,
  );

  final (external, internal) = switch (params.scriptType) {
    ScriptType.bip84 => (
      bdk.Descriptor.newBip84(
        secretKey: descriptorSecretKey,
        keychainKind: bdk.KeychainKind.external_,
        networkKind: bdkNetworkKind,
      ),
      bdk.Descriptor.newBip84(
        secretKey: descriptorSecretKey,
        keychainKind: bdk.KeychainKind.internal,
        networkKind: bdkNetworkKind,
      ),
    ),
    ScriptType.bip49 => (
      bdk.Descriptor.newBip49(
        secretKey: descriptorSecretKey,
        keychainKind: bdk.KeychainKind.external_,
        networkKind: bdkNetworkKind,
      ),
      bdk.Descriptor.newBip49(
        secretKey: descriptorSecretKey,
        keychainKind: bdk.KeychainKind.internal,
        networkKind: bdkNetworkKind,
      ),
    ),
    ScriptType.bip44 => (
      bdk.Descriptor.newBip44(
        secretKey: descriptorSecretKey,
        keychainKind: bdk.KeychainKind.external_,
        networkKind: bdkNetworkKind,
      ),
      bdk.Descriptor.newBip44(
        secretKey: descriptorSecretKey,
        keychainKind: bdk.KeychainKind.internal,
        networkKind: bdkNetworkKind,
      ),
    ),
  };

  final wallet = bdk.Wallet(
    descriptor: external,
    changeDescriptor: internal,
    network: bdkNetwork,
    persister: bdk.Persister.newInMemory(),
    lookahead: 0,
  );

  final blockchain = _createElectrumClient(
    url: params.electrumUrl,
    socks5: params.electrumSocks5,
    timeout: params.electrumTimeout,
    retry: params.electrumRetry,
    validateDomain: params.electrumValidateDomain,
  );

  try {
    final scanRequest = wallet.startFullScan().build();
    final update = blockchain.fullScan(
      request: scanRequest,
      stopGap: params.electrumStopGap,
      batchSize: _batchSizeFor(params.electrumStopGap),
      fetchPrevTxouts: false,
    );
    wallet.applyUpdate(update: update);
  } catch (e, st) {
    log.warning('probe_scan failed', error: e, trace: st);
    rethrow;
  }

  final balance = wallet.balance();
  final transactions = wallet.transactions();

  return (
    satoshis: BigInt.from(balance.confirmed.toSat()),
    transactions: transactions.length,
  );
}

int _batchSizeFor(int stopGap) => (stopGap ~/ 4).clamp(50, 1000);

/// Creates a [bdk.ElectrumClient], retrying once on the rustls CryptoProvider
/// install race across concurrent isolates (full scan, dry scan, sync).
/// electrum-client's install_default check+install is not atomic, so two
/// isolates can both see "not installed" and the loser fails. On retry the
/// provider is already installed and the check short-circuits.
bdk.ElectrumClient _createElectrumClient({
  required String url,
  required String? socks5,
  required int timeout,
  required int retry,
  required bool validateDomain,
}) {
  bdk.ElectrumClient build() => bdk.ElectrumClient(
    url: url,
    socks5: socks5?.isNotEmpty == true ? socks5 : null,
    timeout: timeout.clamp(0, 255),
    retry: retry.clamp(0, 255),
    validateDomain: validateDomain,
  );
  try {
    return build();
  } on bdk.CouldNotCreateConnectionElectrumException catch (e) {
    if (e.errorMessage.contains('Failed to install CryptoProvider')) {
      return build();
    }
    rethrow;
  }
}
