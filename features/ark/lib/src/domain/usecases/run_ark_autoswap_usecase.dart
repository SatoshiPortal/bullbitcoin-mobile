import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

import '../ark_bitcoin_destination_port.dart';
import '../ark_autoswap_settings.dart';
import '../ark_busy_wait.dart';
import '../ark_failure.dart';
import '../repositories/ark_autoswap_repository.dart';
import 'confirm_ark_operation_usecase.dart';
import 'quote_ark_operation_usecase.dart';
import 'read_ark_usecase.dart';

/// Moves the balance above the user's target to Bitcoin once enough of it is close to expiry. Runs before renewal, which leaves out the VTXOs of a pending payment, so nothing is renewed and then moved. Foreground only.
///
/// Whatever stops a transfer leaves the VTXOs where they are and the renewal that follows protects them; the next pass tries again.
final class RunArkAutoswapUsecase {
  final ArkAutoswapRepository _autoswap;
  final ArkBitcoinDestinationPort _destination;
  final ReadArkUsecase _read;
  final SynchronizeArkUsecase _synchronize;
  final QuoteArkOperationUsecase _quote;
  final ConfirmArkOperationUsecase _confirm;
  final String Function() _newOperationId;
  const RunArkAutoswapUsecase(
    this._autoswap,
    this._destination,
    this._read,
    this._synchronize,
    this._quote,
    this._confirm,
    this._newOperationId,
  );

  Future<Result<void, ArkFailure>> execute(ArkAccountId account) async {
    final ArkAutoswapSettings settings;
    switch (await _autoswap.settings(account)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value) when value.active:
        settings = value;
      case Ok():
        return const Ok(null);
    }
    // The balance and expiries of now, not of the last pass.
    final ArkSnapshot snapshot;
    switch (await waitWhileArkBusy(
      () => _synchronize.execute(account, renew: false),
    )) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value) when value.failedStages.isNotEmpty:
        return const Err(ArkServiceUnavailableFailure());
      case Ok(:final value):
        snapshot = value.snapshot;
    }
    ArkAutoswapTransfer? transfer;
    switch (await settle(account)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        transfer = value;
    }
    // One at a time: an unclear outcome is never followed by a second try.
    if (transfer?.operationId != null) return const Ok(null);

    final tip = snapshot.tipHeight;
    final spendable = snapshot.spendable;
    if (tip == null ||
        spendable == null ||
        spendable.value < BigInt.from(settings.triggerSats)) {
      return const Ok(null);
    }
    final expiring = {
      for (final vtxo in snapshot.vtxos)
        if (vtxo.eligibleAt(tip) &&
            vtxo.expiryHeight - tip < ArkAutoswapSettings.expiryWindowBlocks)
          vtxo.id: vtxo.amount.value,
    };
    final expiringSats = expiring.values.fold(BigInt.zero, (a, b) => a + b);
    final excess = spendable.value - BigInt.from(settings.targetSats);
    final gross = expiringSats < excess ? expiringSats : excess;
    if (gross < BigInt.from(ArkAutoswapSettings.minimumTransferSats)) {
      return const Ok(null);
    }

    final String walletId;
    if (settings.recipientWalletId case final chosen?) {
      walletId = chosen;
    } else {
      switch (await _destination.defaultWallet(account)) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          walletId = value;
      }
    }
    if (transfer == null || transfer.walletId != walletId) {
      switch (await _destination.labelledAddress(walletId)) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          transfer = ArkAutoswapTransfer(walletId: walletId, address: value);
      }
      if (await _autoswap.saveTransfer(account, transfer) case Err(
        :final failure,
      )) {
        return Err(failure);
      }
    }
    final address = transfer.address;
    Future<Result<ArkQuote, ArkFailure>> quote(BigInt net) => _quote.execute(
      account,
      ArkQuoteRequest.payment(
        destination: ArkPaymentDestination(
          kind: ArkDestinationKind.bitcoin,
          value: address,
        ),
        amount: Sats(net),
      ),
    );

    // The fee is paid on top of the amount sent: the first quote tells how much to leave for it.
    final BigInt fee;
    switch (await quote(gross)) {
      // Ark is turned off: payments wait, renewal goes on.
      case Err(failure: ArkDisabledFailure()):
        return const Ok(null);
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        fee = value.fee.value;
    }
    final net = gross - fee;
    if (net <= BigInt.zero || !settings.allowsFee(fee: fee, net: net)) {
      return const Ok(null);
    }
    final ArkQuote reviewed;
    switch (await quote(net)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        reviewed = value;
    }
    if (reviewed.net.value != net ||
        net + reviewed.fee.value > gross ||
        !settings.allowsFee(fee: reviewed.fee.value, net: net) ||
        !reviewed.selectedIds.every(expiring.containsKey)) {
      return const Ok(null);
    }

    // Switched off or changed while this was being priced.
    switch (await _autoswap.settings(account)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        if (!value.active ||
            value.triggerSats != settings.triggerSats ||
            value.targetSats != settings.targetSats ||
            value.maxFeePercent != settings.maxFeePercent ||
            value.recipientWalletId != settings.recipientWalletId) {
          return const Ok(null);
        }
    }
    final operationId = _newOperationId();
    if (await _autoswap.saveTransfer(
          account,
          ArkAutoswapTransfer(
            walletId: walletId,
            address: address,
            operationId: operationId,
          ),
        )
        case Err(:final failure)) {
      return Err(failure);
    }
    return (await _confirm.execute(
      account,
      reviewed,
      operationId,
    )).map<void>((_) {});
  }

  /// Follows up a submitted transfer from what is already known locally: labels its transaction once there is one, ends it when the wallet marked its payment successful or failed, or frees the address when nothing was sent. Returns the transfer that remains. Runs whether or not autoswap is still on.
  Future<Result<ArkAutoswapTransfer?, ArkFailure>> settle(
    ArkAccountId account,
  ) async {
    final stored = await _autoswap.transfer(account);
    final ArkAutoswapTransfer transfer;
    switch (stored) {
      case Ok(value: final value?) when value.operationId != null:
        transfer = value;
      case _:
        return stored;
    }
    final ArkSnapshot snapshot;
    switch (await _read.execute(account)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        snapshot = value;
    }
    // An address that a payment has named is never used again, so every movement paying it is this transfer.
    final paying = snapshot.movements.where(
      (movement) =>
          movement.isOnchainSend && movement.sentTo.contains(transfer.address),
    );
    final sent = paying
        .where(
          (movement) =>
              movement.status == ArkMovementStatus.successful ||
              (movement.status != ArkMovementStatus.failed &&
                  movement.transactionId != null),
        )
        .firstOrNull;
    ArkAutoswapTransfer? remaining;
    if (sent != null) {
      // A payment the wallet found on the blockchain by itself has no transaction id.
      if (sent.transactionId case final txid?) {
        if (await _destination.labelTransaction(transfer.walletId, txid)
            case Err(:final failure)) {
          return Err(failure);
        }
      }
    } else if (paying.isEmpty) {
      // The client records an operation before it sends: one that left no record, or failed, sent nothing.
      final operation = snapshot.operations
          .where((operation) => operation.id == transfer.operationId)
          .firstOrNull;
      if (operation != null && operation.status != ArkOperationStatus.failed) {
        return stored;
      }
      remaining = ArkAutoswapTransfer(
        walletId: transfer.walletId,
        address: transfer.address,
      );
    } else if (paying.any(
      (movement) => movement.status != ArkMovementStatus.failed,
    )) {
      return stored;
    }
    return (await _autoswap.saveTransfer(
      account,
      remaining,
    )).map((_) => remaining);
  }
}
