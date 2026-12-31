part of 'receive_bloc.dart';

@freezed
class ReceiveEvent with _$ReceiveEvent {
  const factory ReceiveEvent.receiveBitcoinStarted(ReceiveWallet? wallet) =
      ReceiveBitcoinStarted;
  const factory ReceiveEvent.receiveLightningStarted() =
      ReceiveLightningStarted;
  const factory ReceiveEvent.receivePaymentAnimationsRead(bool enabled) =
      ReceivePaymentAnimationsRead;
  const factory ReceiveEvent.receiveLiquidStarted() = ReceiveLiquidStarted;
  const factory ReceiveEvent.receiveAddressRetried() = ReceiveAddressRetried;
  const factory ReceiveEvent.receiveAmountCurrencyChanged(String currencyCode) =
      ReceiveAmountCurrencyChanged;
  const factory ReceiveEvent.receiveAmountInputChanged(String amount) =
      ReceiveAmountInputChanged;
  const factory ReceiveEvent.receiveAmountQuotesRequested() =
      ReceiveAmountQuotesRequested;
  const factory ReceiveEvent.receiveAmountEntryChanged({
    required BigInt? sats,
    required String currencyCode,
    required String text,
    required double? rate,
    required DateTime? quotedAt,
    required bool isValid,
    required bool isEdit,
  }) = ReceiveAmountEntryChanged;
  const factory ReceiveEvent.receiveAmountConfirmed() = ReceiveAmountConfirmed;
  const factory ReceiveEvent.receiveNoteChanged(String note) =
      ReceiveNoteChanged;
  const factory ReceiveEvent.receiveNoteSaved() = ReceiveNoteSaved;
  const factory ReceiveEvent.receiveAddressLabelAdded(
    String label,
    void Function(bool kept) onDone,
  ) = ReceiveAddressLabelAdded;
  const factory ReceiveEvent.receiveAddressLabelRemoved(
    String label,
    void Function(bool removed) onDone,
  ) = ReceiveAddressLabelRemoved;
  const factory ReceiveEvent.receiveNewAddressGenerated() =
      ReceiveNewAddressGenerated;
  const factory ReceiveEvent.receivePayjoinUpdated(
    PayjoinReceiverSession payjoin,
  ) = ReceivePayjoinUpdated;
  const factory ReceiveEvent.receivePayjoinOriginalTxBroadcasted() =
      ReceivePayjoinOriginalTxBroadcasted;
  const factory ReceiveEvent.receivePayjoinSenderWaitElapsed(String sessionId) =
      ReceivePayjoinSenderWaitElapsed;
  const factory ReceiveEvent.receiveTransactionReceived(
    WalletTransaction tx, {
    required int generation,
  }) = ReceiveTransactionReceived;
  const factory ReceiveEvent.receiveSettlementObserved(WalletTransaction tx) =
      ReceiveSettlementObserved;
  const factory ReceiveEvent.receivePayjoinSettingChanged(bool enabled) =
      ReceivePayjoinSettingChanged;
  const factory ReceiveEvent.receivePayjoinMinAmountChanged(int amountSat) =
      ReceivePayjoinMinAmountChanged;
  const factory ReceiveEvent.receivePayjoinToggled(
    bool enabled,
    Future<bool> Function() requestConsent,
  ) = ReceivePayjoinToggled;
  const factory ReceiveEvent.receiveOrderSwapUpdated(
    Result<OrderSwapRecord, ReceiveFailure> result,
  ) = ReceiveOrderSwapUpdated;
  const factory ReceiveEvent.receiveLightningSwapUpdated(Swap swap) =
      ReceiveLightningSwapUpdated;
}
