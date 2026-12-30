import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:primitives/primitives.dart'
    show
        Network,
        NetworkEnv,
        NetworkPersistenceCode,
        tryNetworkFromPersistenceCode;
import 'package:swaps/src/domain/entities/pending_claim.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/log.dart';

part 'swap_model.freezed.dart';
part 'swap_model.g.dart';

@freezed
sealed class SwapModel with _$SwapModel {
  // Lightning Receive Swap (reverse swap)
  const factory SwapModel.lnReceive({
    required String id,
    required String type,
    required String status,
    required String network,
    required int keyIndex,
    required int creationTime,
    required String receiveWalletId,
    required String invoice,
    String? receiveAddress,
    String? receiveTxid,
    @Default(false) bool wasDirectPayment,
    @Default(false) bool preimageSent,
    String? pendingClaimTx,
    String? pendingClaimTxid,
    int? pendingClaimFee,
    String? pendingClaimAddress,
    @Default(0) int pendingClaimFailedBroadcasts,
    int? completionTime,
    int? boltzFees,
    int? lockupFees,
    int? claimFees,
    int? expectedOnchainAmount,
    @Default(false) bool recovered,
    @Default('boltz') String provider,
  }) = LnReceiveSwapModel;

  // Lightning Send Swap (submarine swap)
  const factory SwapModel.lnSend({
    required String id,
    required String type,
    required String status,
    required String network,
    required int keyIndex,
    required int creationTime,
    required String sendWalletId,
    required String invoice,
    required String paymentAddress,
    required int paymentAmount,
    String? sendTxid,
    String? pendingLockupTx,
    String? pendingLockupTxid,
    String? preimage,
    String? refundAddress,
    String? refundTxid,
    int? completionTime,
    int? boltzFees,
    int? lockupFees,
    int? claimFees,
    int? refundFees,
    @Default(false) bool recovered,
    @Default('boltz') String provider,
  }) = LnSendSwapModel;

  // Chain Swap (between BTC and L-BTC)
  const factory SwapModel.chain({
    required String id,
    required String type,
    required String status,
    required String network,
    required int keyIndex,
    required int creationTime,
    required String sendWalletId,
    required String paymentAddress,
    required int paymentAmount,
    String? sendTxid,
    String? pendingLockupTx,
    String? pendingLockupTxid,
    String? receiveWalletId,
    String? receiveAddress,
    String? receiveTxid,
    @Default(false) bool preimageSent,
    @Default(false) bool serverLockupSeen,
    String? pendingClaimTx,
    String? pendingClaimTxid,
    int? pendingClaimFee,
    String? pendingClaimAddress,
    @Default(0) int pendingClaimFailedBroadcasts,
    String? refundAddress,
    String? refundTxid,
    int? completionTime,
    int? boltzFees,
    int? lockupFees,
    int? claimFees,
    int? refundFees,
    int? serverNetworkFees,
    int? expectedOnchainAmount,
    @Default(false) bool recovered,
    @Default('boltz') String provider,
  }) = ChainSwapModel;

  const SwapModel._();

  factory SwapModel.fromEntity(Swap swap) {
    return switch (swap) {
      LnReceiveSwap(
        id: final id,
        keyIndex: final keyIndex,
        type: final type,
        status: final status,
        network: final network,
        creationTime: final creationTime,
        receiveWalletId: final receiveWalletId,
        invoice: final invoice,
        receiveAddress: final receiveAddress,
        receiveTxid: final receiveTxid,
        wasDirectPayment: final wasDirectPayment,
        preimageSent: final preimageSent,
        pendingClaim: final pendingClaim,
        refusedClaims: final refusedClaims,
        fees: final fees,
        expectedOnchainAmount: final expectedOnchainAmount,
        completionTime: final completionTime,
        recovered: final recovered,
        provider: final provider,
      ) =>
        SwapModel.lnReceive(
          id: id,
          type: type.name,
          status: status.name,
          network: network.persistenceCode,
          keyIndex: keyIndex,
          creationTime: creationTime.millisecondsSinceEpoch,
          receiveWalletId: receiveWalletId,
          invoice: invoice,
          receiveAddress: receiveAddress,
          receiveTxid: receiveTxid,
          wasDirectPayment: wasDirectPayment,
          preimageSent: preimageSent,
          pendingClaimTx: pendingClaim?.txHex,
          pendingClaimTxid: pendingClaim?.txid,
          pendingClaimFee: pendingClaim?.feeSat,
          pendingClaimAddress: pendingClaim?.address,
          pendingClaimFailedBroadcasts: pendingClaim == null
              ? 0
              : refusedClaims,
          completionTime: completionTime?.millisecondsSinceEpoch,
          boltzFees: fees?.boltzFee,
          lockupFees: fees?.lockupFee,
          claimFees: fees?.claimFee,
          expectedOnchainAmount: expectedOnchainAmount,
          recovered: recovered,
          provider: provider.name,
        ),
      LnSendSwap(
        id: final id,
        keyIndex: final keyIndex,
        type: final type,
        status: final status,
        network: final network,
        creationTime: final creationTime,
        sendWalletId: final sendWalletId,
        invoice: final invoice,
        paymentAddress: final paymentAddress,
        paymentAmount: final paymentAmount,
        sendTxid: final sendTxid,
        pendingLockupTx: final pendingLockupTx,
        pendingLockupTxid: final pendingLockupTxid,
        preimage: final preimage,
        refundAddress: final refundAddress,
        refundTxid: final refundTxid,
        fees: final fees,
        completionTime: final completionTime,
        recovered: final recovered,
        provider: final provider,
      ) =>
        SwapModel.lnSend(
          id: id,
          type: type.name,
          status: status.name,
          network: network.persistenceCode,
          keyIndex: keyIndex,
          creationTime: creationTime.millisecondsSinceEpoch,
          sendWalletId: sendWalletId,
          invoice: invoice,
          paymentAddress: paymentAddress,
          paymentAmount: paymentAmount,
          sendTxid: sendTxid,
          pendingLockupTx: pendingLockupTx,
          pendingLockupTxid: pendingLockupTxid,
          preimage: preimage,
          refundAddress: refundAddress,
          refundTxid: refundTxid,
          completionTime: completionTime?.millisecondsSinceEpoch,
          boltzFees: fees?.boltzFee,
          lockupFees: fees?.lockupFee,
          claimFees: fees?.claimFee,
          refundFees: fees?.refundFee,
          recovered: recovered,
          provider: provider.name,
        ),
      ChainSwap(
        id: final id,
        keyIndex: final keyIndex,
        type: final type,
        status: final status,
        network: final network,
        creationTime: final creationTime,
        sendWalletId: final sendWalletId,
        sendTxid: final sendTxid,
        pendingLockupTx: final pendingLockupTx,
        pendingLockupTxid: final pendingLockupTxid,
        paymentAddress: final paymentAddress,
        paymentAmount: final paymentAmount,
        receiveWalletId: final receiveWalletId,
        receiveAddress: final receiveAddress,
        receiveTxid: final receiveTxid,
        preimageSent: final preimageSent,
        serverLockupSeen: final serverLockupSeen,
        pendingClaim: final pendingClaim,
        refusedClaims: final refusedClaims,
        refundAddress: final refundAddress,
        refundTxid: final refundTxid,
        fees: final fees,
        expectedOnchainAmount: final expectedOnchainAmount,
        completionTime: final completionTime,
        recovered: final recovered,
        provider: final provider,
      ) =>
        SwapModel.chain(
          id: id,
          type: type.name,
          status: status.name,
          network: network.persistenceCode,
          keyIndex: keyIndex,
          creationTime: creationTime.millisecondsSinceEpoch,
          sendWalletId: sendWalletId,
          sendTxid: sendTxid,
          pendingLockupTx: pendingLockupTx,
          pendingLockupTxid: pendingLockupTxid,
          paymentAddress: paymentAddress,
          paymentAmount: paymentAmount,
          receiveWalletId: receiveWalletId,
          receiveAddress: receiveAddress,
          receiveTxid: receiveTxid,
          preimageSent: preimageSent,
          serverLockupSeen: serverLockupSeen,
          pendingClaimTx: pendingClaim?.txHex,
          pendingClaimTxid: pendingClaim?.txid,
          pendingClaimFee: pendingClaim?.feeSat,
          pendingClaimAddress: pendingClaim?.address,
          pendingClaimFailedBroadcasts: pendingClaim == null
              ? 0
              : refusedClaims,
          refundAddress: refundAddress,
          refundTxid: refundTxid,
          completionTime: completionTime?.millisecondsSinceEpoch,
          boltzFees: fees?.boltzFee,
          lockupFees: fees?.lockupFee,
          claimFees: fees?.claimFee,
          refundFees: fees?.refundFee,
          serverNetworkFees: fees?.serverNetworkFees,
          expectedOnchainAmount: expectedOnchainAmount,
          recovered: recovered,
          provider: provider.name,
        ),
    };
  }

  Swap toEntity() {
    final swapType = _stored(SwapType.values, type, 'type');
    final swapStatus = _stored(SwapStatus.values, status, 'status');
    final swapProvider = _stored(SwapProvider.values, provider, 'provider');
    final resolvedNetwork = tryNetworkFromPersistenceCode(network);
    if (resolvedNetwork == null) {
      throw const FormatException('Stored swap has an unknown network');
    }
    final creationDateTime = DateTime.fromMillisecondsSinceEpoch(creationTime);

    return switch (this) {
      LnReceiveSwapModel(
        :final id,
        :final keyIndex,
        :final receiveWalletId,
        :final invoice,
        :final receiveAddress,
        :final receiveTxid,
        :final wasDirectPayment,
        :final preimageSent,
        :final pendingClaimTx,
        :final pendingClaimTxid,
        :final pendingClaimFee,
        :final pendingClaimAddress,
        :final pendingClaimFailedBroadcasts,
        :final boltzFees,
        :final lockupFees,
        :final claimFees,
        :final expectedOnchainAmount,
        :final completionTime,
        :final recovered,
      ) =>
        Swap.lnReceive(
          id: id,
          keyIndex: keyIndex,
          type: swapType,
          status: swapStatus,
          network: resolvedNetwork,
          creationTime: creationDateTime,
          receiveWalletId: receiveWalletId,
          invoice: invoice,
          receiveAddress: receiveAddress,
          receiveTxid: receiveTxid,
          wasDirectPayment: wasDirectPayment,
          preimageSent: preimageSent,
          pendingClaim: _pendingClaim(
            pendingClaimTx,
            pendingClaimTxid,
            pendingClaimFee,
            pendingClaimAddress,
          ),
          refusedClaims: pendingClaimFailedBroadcasts,
          fees: SwapFees(
            boltzFee: boltzFees,
            lockupFee: lockupFees,
            claimFee: claimFees,
          ),
          expectedOnchainAmount: expectedOnchainAmount,
          completionTime: completionTime != null
              ? DateTime.fromMillisecondsSinceEpoch(completionTime)
              : null,
          recovered: recovered,
          provider: swapProvider,
        ),
      LnSendSwapModel(
        :final id,
        :final keyIndex,
        :final sendWalletId,
        :final invoice,
        :final paymentAddress,
        :final paymentAmount,
        :final sendTxid,
        :final pendingLockupTx,
        :final pendingLockupTxid,
        :final preimage,
        :final refundAddress,
        :final refundTxid,
        :final boltzFees,
        :final lockupFees,
        :final claimFees,
        :final refundFees,
        :final completionTime,
        :final recovered,
      ) =>
        Swap.lnSend(
          id: id,
          keyIndex: keyIndex,
          type: swapType,
          status: swapStatus,
          network: resolvedNetwork,
          creationTime: creationDateTime,
          sendWalletId: sendWalletId,
          invoice: invoice,
          paymentAddress: paymentAddress,
          paymentAmount: paymentAmount,
          sendTxid: sendTxid,
          pendingLockupTx: pendingLockupTx,
          pendingLockupTxid: pendingLockupTxid,
          preimage: preimage,
          refundAddress: refundAddress,
          refundTxid: refundTxid,
          fees: SwapFees(
            boltzFee: boltzFees,
            lockupFee: lockupFees,
            claimFee: claimFees,
            refundFee: refundFees,
          ),
          completionTime: completionTime != null
              ? DateTime.fromMillisecondsSinceEpoch(completionTime)
              : null,
          recovered: recovered,
          provider: swapProvider,
        ),
      ChainSwapModel(
        :final id,
        :final keyIndex,
        :final sendWalletId,
        :final sendTxid,
        :final pendingLockupTx,
        :final pendingLockupTxid,
        :final receiveWalletId,
        :final receiveAddress,
        :final receiveTxid,
        :final preimageSent,
        :final serverLockupSeen,
        :final pendingClaimTx,
        :final pendingClaimTxid,
        :final pendingClaimFee,
        :final pendingClaimAddress,
        :final pendingClaimFailedBroadcasts,
        :final paymentAddress,
        :final paymentAmount,
        :final refundAddress,
        :final refundTxid,
        :final boltzFees,
        :final lockupFees,
        :final claimFees,
        :final refundFees,
        :final serverNetworkFees,
        :final expectedOnchainAmount,
        :final completionTime,
        :final recovered,
      ) =>
        Swap.chain(
          id: id,
          keyIndex: keyIndex,
          type: swapType,
          status: swapStatus,
          network: resolvedNetwork,
          creationTime: creationDateTime,
          sendWalletId: sendWalletId,
          sendTxid: sendTxid,
          pendingLockupTx: pendingLockupTx,
          pendingLockupTxid: pendingLockupTxid,
          paymentAddress: paymentAddress,
          paymentAmount: paymentAmount,
          receiveWalletId: receiveWalletId,
          receiveAddress: receiveAddress,
          receiveTxid: receiveTxid,
          preimageSent: preimageSent,
          serverLockupSeen: serverLockupSeen,
          pendingClaim: _pendingClaim(
            pendingClaimTx,
            pendingClaimTxid,
            pendingClaimFee,
            pendingClaimAddress,
          ),
          refusedClaims: pendingClaimFailedBroadcasts,
          refundAddress: refundAddress,
          refundTxid: refundTxid,
          fees: SwapFees(
            boltzFee: boltzFees,
            lockupFee: lockupFees,
            claimFee: claimFees,
            refundFee: refundFees,
            serverNetworkFees: serverNetworkFees,
          ),
          expectedOnchainAmount: expectedOnchainAmount,
          completionTime: completionTime != null
              ? DateTime.fromMillisecondsSinceEpoch(completionTime)
              : null,
          recovered: recovered,
          provider: swapProvider,
        ),
    };
  }

  // Common helper methods
  String get swapId => switch (this) {
    LnReceiveSwapModel(:final id) => id,
    LnSendSwapModel(:final id) => id,
    ChainSwapModel(:final id) => id,
  };

  static T _stored<T extends Enum>(List<T> values, String name, String what) {
    final value = values.asNameMap()[name];
    if (value == null) {
      throw FormatException('Stored swap has an unknown $what');
    }
    return value;
  }

  /// The chain-qualified network this persisted swap belongs to.
  ///
  /// Every storage identity is `(network, id)`; an unreadable code is a
  /// corrupted row, never a guess between Bitcoin and Liquid.
  Network get networkObject {
    final resolved = tryNetworkFromPersistenceCode(network);
    if (resolved == null) {
      throw FormatException('Unknown stored swap network "$network"');
    }
    return resolved;
  }

  NetworkEnv get environment => networkObject.env;

  // Factory methods for JSON serialization/deserialization
  factory SwapModel.fromJson(Map<String, dynamic> json) =>
      _$SwapModelFromJson(json);
}

PendingClaim? _pendingClaim(
  String? txHex,
  String? txid,
  int? feeSat,
  String? address,
) => txHex == null || txid == null || feeSat == null || address == null
    ? null
    : PendingClaim(txHex: txHex, txid: txid, feeSat: feeSat, address: address);

/// The swaps of [models] that decode; a row that does not is left in storage
/// and out of the list, so one damaged row never hides the others.
List<Swap> readableSwaps(Iterable<SwapModel> models) {
  final swaps = <Swap>[];
  var unreadable = 0;
  for (final model in models) {
    try {
      swaps.add(model.toEntity());
    } on FormatException {
      unreadable++;
    }
  }
  if (unreadable > 0) {
    swapsLog.warning(
      'SWAPS: unreadable stored swap(s) skipped count=$unreadable',
    );
  }
  return swaps;
}
