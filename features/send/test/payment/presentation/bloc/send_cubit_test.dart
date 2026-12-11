import 'package:send/src/payment/domain/usecases/watch_send_settlement_usecase.dart';
import 'package:swaps/order_swaps.dart';
import 'package:spend/spend.dart';

import '../../testing/send_spend_test_double.dart';

import 'package:spend/testing.dart';
import 'package:send/src/payment/domain/usecases/load_send_display_preferences_usecase.dart';
import 'package:send/src/payment/domain/usecases/load_send_network_fees_usecase.dart';
import 'package:send/src/payment/domain/send_amount_conversion.dart';

import 'send_qr_network_regression.dart';

import 'package:send/src/payment/domain/usecases/prepare_internal_recipient_usecase.dart';
import 'package:send/src/payment/domain/usecases/retry_payjoin_proposal_usecase.dart';

import 'dart:io';

import 'package:spend/legacy_exceptions.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:send/src/payment/domain/usecases/watch_wallet_revisions_usecase.dart';
import 'package:sync/sync.dart'
    show
        BitcoinSpendStatus,
        WalletKey,
        WalletLifecycle,
        WalletRevision,
        WalletRevisionState;
import 'package:secrets/secrets.dart' show WalletSigner;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:signers/signers.dart';
import 'package:fees/fees.dart';
import 'package:preferences/preferences.dart';
import 'package:send/src/payment/domain/usecases/verify_chain_swap_amount_send_usecase.dart';
import 'package:send/src/payment/domain/send_source.dart';

import '../../testing/send_source_fixture.dart';

import 'package:coins/coins.dart';
import 'package:send/send.dart';
import 'package:send/src/payment/domain/usecases/load_send_sources_usecase.dart';
import 'package:send/src/payment/domain/usecases/load_send_coins_usecase.dart';
import 'package:send/src/payment/domain/usecases/validate_bitcoin_selection_usecase.dart';
import 'package:transactions/transactions.dart';
import 'package:labels/labels.dart';
import 'package:send/src/payment/domain/usecases/create_send_cross_chain_swap_usecase.dart';
import 'package:send/src/payment/domain/usecases/create_send_swap_usecase.dart';
import 'package:address_view/payment_destination.dart';
import 'package:send/src/payment/domain/usecases/get_send_payjoin_enabled_usecase.dart';
import 'package:send/src/payment/domain/usecases/get_send_cross_chain_quote_usecase.dart';
import 'package:send/src/payment/domain/usecases/get_send_swap_quote_usecase.dart';
import 'package:send/src/payment/domain/usecases/resolve_lightning_address_usecase.dart';
import 'package:send/src/payment/domain/usecases/resolve_selected_inputs_usecase.dart';
import 'package:send/src/payment/domain/usecases/select_best_wallet_usecase.dart';
import 'package:send/src/payment/domain/usecases/send_with_payjoin_usecase.dart';
import 'package:send/src/payment/domain/usecases/broadcast_payjoin_original_usecase.dart';
import 'package:send/src/payment/domain/usecases/get_visible_payjoin_transaction_usecase.dart';
import 'package:send/src/payment/domain/usecases/get_adoptable_payjoin_sender_usecase.dart';
import 'package:send/src/payment/domain/usecases/watch_payjoin_usecase.dart';
import 'package:send/src/payment/domain/usecases/verify_exchange_payin_usecase.dart';
import 'package:send/src/payment/domain/usecases/update_send_swap_payin_usecase.dart';
import 'package:send/src/payment/domain/usecases/validate_coin_control_payment_request_usecase.dart';
import 'package:send/src/payment/domain/usecases/watch_send_swap_usecase.dart';
import 'package:send/src/payment/domain/usecases/create_boltz_send_swap_usecase.dart';
import 'package:send/src/payment/domain/usecases/get_send_swap_route_usecase.dart';
import 'package:send/src/payment/domain/lnurl_pay_limits.dart';
import 'package:send/src/payment/domain/lnurl_pay_limits_repository.dart';
import 'package:send/src/payment/domain/usecases/load_lnurl_pay_limits_usecase.dart';
import 'package:swaps/swaps.dart' as boltz;
import 'package:swaps/swaps.dart' show SwapRoute;
import 'package:satoshifier/payment_request.dart';
import 'package:send/src/payment/domain/usecases/prepare_sp_payment_for_send_usecase.dart';
import 'package:send/src/payment/domain/sp_send_wallet.dart';
import 'package:send/src/payment/domain/usecases/refresh_sp_wallet_for_send_usecase.dart';
import 'package:send/src/payment/domain/usecases/send_sp_payment_for_send_usecase.dart';
import 'package:send/src/payment/domain/usecases/get_sp_network_for_send_usecase.dart';
import 'package:send/src/payment/domain/usecases/validate_sp_amount_for_send_usecase.dart';
import 'package:send/src/payment/domain/usecases/validate_sp_recipient_for_send_usecase.dart';
import 'package:send/src/payment/presentation/bloc/send_cubit.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:silent/silent.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullPaymentDestinationInput, BullSettingsEntryTile;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send/src/payment/presentation/send_wallet_view.dart';
import 'package:send/src/payment/presentation/send_mode.dart';
import 'package:send/src/payment/presentation/send_ark_cubit.dart';
import 'package:send/src/payment/send_payment_links.dart';
import 'package:send/src/payment/send_router.dart';
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;

import '../../testing/send_test_localizations.dart';

import 'package:coins/testing.dart';

import 'package:send/src/payment/domain/usecases/load_send_label_suggestions_usecase.dart';
import 'package:send/src/payment/domain/usecases/store_send_transaction_label_usecase.dart';

class _BroadcastReporter extends Mock implements LoggerReporter {}

class _MockLabels extends Mock implements Labels {}

class _MockSelectBestWalletUsecase extends Mock
    implements SelectBestWalletUsecase {}

class _MockDetectBitcoinStringUsecase extends Mock
    implements DetectBitcoinStringUsecase {}

class _MockPreferences extends Mock implements Preferences {}

class _MockSend extends Mock implements Send {}

class _MockLinkSilent extends Mock implements Silent {}

class _MockLnurlPayLimitsRepository extends Mock
    implements LnurlPayLimitsRepository {}

LnurlPayLimits _lnurlLimits(
  int minimumMsat,
  int maximumMsat, {
  String? description,
}) =>
    LnurlPayLimits.fromMillisatoshis(
      BigInt.from(minimumMsat),
      BigInt.from(maximumMsat),
      description: description,
    ) ??
    (throw StateError('Invalid LNURL limits fixture'));

class _MockFees extends Mock implements Fees {}

class _MockCoins extends Mock implements Coins {}

Future<Result<List<WalletUtxo>, CoinsFailure>> Function(Invocation) _coinAnswer(
  FutureOr<List<WalletUtxo>> Function(Invocation) load,
) =>
    (invocation) async => Ok(await load(invocation));

class _MockPrepareBitcoinSendUsecase extends Mock
    implements PrepareSendBitcoinTransactionUsecase {}

class _MockValidateBitcoinSelectionUsecase extends Mock
    implements ValidateBitcoinSelectionUsecase {}

class _MockPrepareLiquidSendUsecase extends Mock
    implements PrepareLiquidSendUsecase {}

class _MockSendWithPayjoinUsecase extends Mock
    implements SendWithPayjoinUsecase {}

class _MockWatchPayjoinUsecase extends Mock implements WatchPayjoinUsecase {}

class _MockGetAdoptablePayjoinSenderUsecase extends Mock
    implements GetAdoptablePayjoinSenderUsecase {}

class _MockBroadcastPayjoinOriginalUsecase extends Mock
    implements BroadcastPayjoinOriginalUsecase {}

class _MockGetVisiblePayjoinTransactionUsecase extends Mock
    implements GetVisiblePayjoinTransactionUsecase {}

class _MockPayjoinSessions extends Mock implements PayjoinSessions {}

class _MockSendSources extends Mock implements LoadSendSourcesUsecase {}

class _MockCreateSendSwapUsecase extends Mock
    implements CreateSendSwapUsecase {}

class _MockGetSendSwapQuoteUsecase extends Mock
    implements GetSendSwapQuoteUsecase {}

class _MockCreateSendCrossChainSwapUsecase extends Mock
    implements CreateSendCrossChainSwapUsecase {}

class _MockGetSendCrossChainQuoteUsecase extends Mock
    implements GetSendCrossChainQuoteUsecase {}

class _MockResolveLightningAddressUsecase extends Mock
    implements ResolveLightningAddressUsecase {}

class _MockUpdateSendSwapPayinUsecase extends Mock
    implements UpdateSendSwapPayinUsecase {}

class _MockWatchSendSwapUsecase extends Mock implements WatchSendSwapUsecase {}

class _MockOrderSwapQuote extends Mock implements OrderSwapQuote {}

class _MockOrderSwapRecord extends Mock implements OrderSwapRecord {}

class _MockGetSwapLimitsAndFeesUsecase extends Mock
    implements boltz.GetSwapLimitsAndFeesUsecase {}

class _MockCreateBitcoinToLiquidSwapUsecase extends Mock
    implements boltz.CreateBitcoinToLiquidSwapUsecase {}

class _MockCreateLiquidToBitcoinSwapUsecase extends Mock
    implements boltz.CreateLiquidToBitcoinSwapUsecase {}

class _MockOrderSwap extends Mock implements OrderSwap {}

class _MockSignBitcoinTxUsecase extends Mock implements SignBitcoinTxUsecase {}

class _MockSignLiquidTxUsecase extends Mock implements SignLiquidTxUsecase {}

class _MockBroadcastBitcoinTransactionUsecase extends Mock
    implements BroadcastBitcoinTransactionUsecase {}

class _MockBroadcastLiquidTransactionUsecase extends Mock
    implements BroadcastLiquidTransactionUsecase {}

class _MockCalculateLiquidAbsoluteFeesUsecase extends Mock
    implements CalculateLiquidAbsoluteFeesUsecase {}

class _MockCalculateLiquidPsetSizeUsecase extends Mock
    implements CalculateLiquidPsetSizeUsecase {}

class _MockWatchWalletTransactionByTxIdUsecase extends Mock
    implements Transactions {}

class _MockCalculateBitcoinAbsoluteFeesUsecase extends Mock
    implements CalculateBitcoinAbsoluteFeesUsecase {}

class _MockVerifyChainSwapAmountSendUsecase extends Mock
    implements VerifyChainSwapAmountSendUsecase {}

class _MockVerifyExchangePayinUsecase extends Mock
    implements VerifyExchangePayinUsecase {}

class _MockPreviewBitcoinFeeUsecase extends Mock
    implements PreviewBitcoinFeeUsecase {}

class _MockPreviewBitcoinFeePresetsUsecase extends Mock
    implements PreviewBitcoinFeePresetsUsecase {}

class _MockConsolidation extends Mock implements Consolidation {}

class _MockGetSendPayjoinEnabledUsecase extends Mock
    implements GetSendPayjoinEnabledUsecase {}

class _MockVerifySignedTxUsecase extends Mock
    implements VerifySendSignedTxUsecase {}

class _FakeNewLabel extends Fake implements NewLabel {}

/// Test seam: [SendCubit]'s payjoin watcher ([_watchPayjoin]) is private and
/// only started from the tail of the public [SendCubit.signTransaction]. This
/// subclass exposes [emit] so a test can stage exactly the precondition state
/// that drives `signTransaction` into its payjoin branch — nothing about the
/// production class is changed; the tests exercise the real
/// `signTransaction` → `_watchPayjoin` code path.
class _MockValidateSpRecipientForSendUsecase extends Mock
    implements ValidateSpRecipientForSendUsecase {}

class _MockValidateSpAmountForSendUsecase extends Mock
    implements ValidateSpAmountForSendUsecase {}

class _MockGetSpNetworkForSendUsecase extends Mock
    implements GetSpNetworkForSendUsecase {}

GetSpNetworkForSendUsecase _spNetworkStub([
  BitcoinNetwork network = BitcoinNetwork.mainnet,
]) {
  final stub = _MockGetSpNetworkForSendUsecase();
  when(stub.execute).thenAnswer((_) async => Ok(network));
  return stub;
}

class _MockPrepareSpPaymentForSendUsecase extends Mock
    implements PrepareSpPaymentForSendUsecase {}

class _MockSendSpPaymentForSendUsecase extends Mock
    implements SendSpPaymentForSendUsecase {}

class _MockRefreshSpWalletForSendUsecase extends Mock
    implements RefreshSpWalletForSendUsecase {}

class _MockGetSendSwapRouteUsecase extends Mock
    implements GetSendSwapRouteUsecase {}

class _MockCreateBoltzSendSwapUsecase extends Mock
    implements CreateBoltzSendSwapUsecase {}

class _MockRecordSwapLockupUsecase extends Mock
    implements boltz.RecordSwapLockupUsecase {}

class _MockRecordPendingSwapLockupUsecase extends Mock
    implements boltz.RecordPendingSwapLockupUsecase {}

class _MockDropPendingSwapLockupUsecase extends Mock
    implements boltz.DropPendingSwapLockupUsecase {}

class _MockWatchSwapUsecase extends Mock implements boltz.WatchSwapUsecase {}

class _MockPrepareInternalRecipient extends Mock
    implements PrepareInternalRecipientUsecase {}

class _TestableSendCubit extends SendCubit {
  _TestableSendCubit({
    super.prepareInternalRecipientUsecase,
    super.readAmountQuotes,
    super.mode,
    super.watchWalletRevisionsUsecase,
    super.walletKey,
    super.initialSweepOutpoints,
    super.initialSelectedOutpoints,
    required super.loadSendLabelSuggestions,
    required super.storeSendTransactionLabel,
    required super.bestWalletUsecase,
    required super.detectBitcoinStringUsecase,
    required super.loadPreferencesUsecase,
    required super.readExchangeRate,
    required super.loadNetworkFeesUsecase,
    required super.loadCoins,
    required super.validateBitcoinSelectionUsecase,
    required super.spend,
    required super.sendWithPayjoinUsecase,
    required super.watchPayjoinUsecase,
    required super.getAdoptablePayjoinSenderUsecase,
    required super.broadcastPayjoinOriginalUsecase,
    required super.getVisiblePayjoinTransactionUsecase,
    required super.retryPayjoinProposalUsecase,
    required super.loadSources,
    required super.createSendSwapUsecase,
    required super.getSendSwapQuoteUsecase,
    required super.createSendCrossChainSwapUsecase,
    required super.getSendCrossChainQuoteUsecase,
    required super.resolveLightningAddressUsecase,
    required super.loadLnurlPayLimitsUsecase,
    required super.updateSendSwapPayinUsecase,
    required super.watchSendSwapUsecase,
    required super.watchSettlement,
    required super.verifyChainSwapAmountSendUsecase,
    required super.verifyExchangePayinUsecase,
    required super.consolidation,
    required super.getSendPayjoinEnabledUsecase,
    required super.validateSpRecipientForSendUsecase,
    required super.validateSpAmountForSendUsecase,
    required super.getSpNetworkForSendUsecase,
    required super.prepareSpPaymentForSendUsecase,
    required super.sendSpPaymentForSendUsecase,
    required super.refreshSpWalletForSendUsecase,
    required super.resolveSelectedInputsUsecase,
    required super.validateCoinControlPaymentRequestUsecase,
    required super.getSendSwapRouteUsecase,
    required super.createBoltzSendSwapUsecase,
    required super.recordSwapLockupUsecase,
    required super.recordPendingSwapLockupUsecase,
    required super.dropPendingSwapLockupUsecase,
    required super.watchSwapUsecase,
    required super.getSwapLimitsAndFeesUsecase,
    required super.createBitcoinToLiquidSwapUsecase,
    required super.createLiquidToBitcoinSwapUsecase,
    super.parsePaymentRequest,
  });

  void setStateForTest(SendState state) {
    final psbt = state.unsignedPsbt;
    final signed = state.signedBitcoinTx ?? state.signedBitcoinPsbt;
    final preparation = psbt == null || state.selectedWallet?.isLiquid == true
        ? null
        : state.bitcoinPreparation ??
              SpendFixtures.preparedBitcoin(
                unsignedPsbt: psbt,
                fee: Sats.fromInt(state.bitcoinAbsoluteFeesSat ?? 200),
                txSize: state.bitcoinTxSize ?? 110,
              );
    emit(
      state.copyWith(
        bitcoinPreparation: preparation,
        bitcoinSignature: signed == null
            ? null
            : SpendFixtures.signedBitcoin(signed),
      ),
    );
  }
}

SendSource _bitcoinLocalWallet({WalletSigner signer = WalletSigner.local}) =>
    sendSourceFixture(
      id: 'w1',
      network: BitcoinNetwork.mainnet,
      balanceSat: BigInt.from(1000000),
      signer: signer,
    );

SendSource _liquidWallet({
  required int balanceSat,
  LiquidNetwork network = LiquidNetwork.mainnet,
}) => sendSourceFixture(
  id: network == LiquidNetwork.regtest ? 'w-liquid:regtest' : 'w-liquid',
  network: network,
  balanceSat: BigInt.from(balanceSat),
);

SendSource _bitcoinWallet({
  required int balanceSat,
  WalletSigner signer = WalletSigner.local,
  BitcoinNetwork network = BitcoinNetwork.mainnet,
}) => sendSourceFixture(
  id: network == BitcoinNetwork.regtest ? 'w-bitcoin:regtest' : 'w-bitcoin',
  network: network,
  balanceSat: BigInt.from(balanceSat),
  signer: signer,
);

SendSource _bitcoinWatchOnlyWallet() => sendSourceFixture(
  id: 'w1',
  network: BitcoinNetwork.mainnet,
  balanceSat: BigInt.from(1000000),
  signer: WalletSigner.none,
);

SendSource _bitcoinHardwareWallet() => sendSourceFixture(
  id: 'w1',
  network: BitcoinNetwork.mainnet,
  balanceSat: BigInt.from(1000000),
  signerDevice: SignerDevice.ledgerNanoX,
  signer: WalletSigner.remote,
);

WalletUtxo _utxo({
  required int amountSat,
  int vout = 0,
  bool isFrozen = false,
}) => WalletUtxo.bitcoin(
  walletId: 'w-bitcoin',
  txId: 'a' * 64,
  vout: vout,
  scriptPubkey: Uint8List(0),
  amountSat: BigInt.from(amountSat),
  address: 'bc1-utxo',
  isFrozen: isFrozen,
);

FeeOptions _feeOptions() => const FeeOptions(
  fastest: RelativeFee(25),
  economic: RelativeFee(25),
  slow: RelativeFee(25),
  minRelay: RelativeFee(25),
);

const _sweepFeeOptions = FeeOptions(
  fastest: NetworkFee.relativeSatPerKwu(500),
  economic: NetworkFee.relativeSatPerKwu(250),
  slow: NetworkFee.relativeSatPerKwu(125),
  minRelay: RelativeFee(25),
);

Bip21PaymentRequest _payjoinBip21() => const PaymentRequest.bip21(
  network: BitcoinNetwork.mainnet,
  uri: 'bitcoin:bc1qaddr?amount=0.0005&pj=https://payjo.in',
  address: 'bc1qaddr',
  amountSat: 50000,
  pj: 'https://payjo.in',
) as Bip21PaymentRequest;

const _canonicalSenderUri =
    'bitcoin:bc1qaddr?amount=0.0005&pj=HTTPS://PAYJO.IN';

PayjoinSenderSession _sender({
  required PayjoinStatus status,
  String uri = 'bitcoin:bc1qaddr?amount=0.0005&pj=https://payjo.in',
  String? txId,
  String originalTxId = 'sender-orig-txid',
  PayjoinSpendBlockedFailure? spendFailure,
}) => PayjoinSenderSession(
  spendFailure: spendFailure,
  status: status,
  uri: uri,
  network: BitcoinNetwork.mainnet,
  walletId: 'w1',
  originalTransactionId: originalTxId,
  amount: Sats.fromInt(50000),
  createdAt: DateTime(2026),
  expiresAt: DateTime.now().add(const Duration(minutes: 1)),
  transactionId: txId,
);

Matcher _paysTo(String address, {int? amountSat}) =>
    predicate<List<BitcoinTransactionRecipient>>(
      (recipients) =>
          recipients.length == 1 &&
          recipients.single.address == address &&
          recipients.single.amountSat ==
              (amountSat == null ? null : Sats.fromInt(amountSat)),
    );

Matcher _toAddress(String address) =>
    isA<boltz.ToAddress>().having((d) => d.address, 'address', address);

extension on SendCubit {
  /// Scans [raw], then confirms a valid recipient as the Continue button does.
  Future<void> scanAndContinue(String raw) async {
    await onScannedPaymentRequest(raw);
    if (state.hasValidPaymentRequest && state.failure == null) {
      await continueOnAddressConfirmed();
    }
  }
}

void main() {
  late _MockRetryPayjoinProposalUsecase retryPayjoinProposalUsecase;
  late _MockLabels labelsFacade;
  late _MockSelectBestWalletUsecase bestWalletUsecase;
  late _MockDetectBitcoinStringUsecase detectBitcoinStringUsecase;
  late _MockPreferences getSettingsUsecase;
  late _MockSend send;
  late _MockFees feeEstimates;
  late _MockCoins coins;
  late _MockPrepareBitcoinSendUsecase prepareBitcoinSendUsecase;
  late _MockValidateBitcoinSelectionUsecase validateBitcoinSelectionUsecase;
  late _MockPrepareLiquidSendUsecase prepareLiquidSendUsecase;
  late _MockSendWithPayjoinUsecase sendWithPayjoinUsecase;
  late _MockWatchPayjoinUsecase watchPayjoinUsecase;
  late _MockGetAdoptablePayjoinSenderUsecase getAdoptablePayjoinSenderUsecase;
  late _MockBroadcastPayjoinOriginalUsecase broadcastPayjoinOriginalUsecase;
  late _MockGetVisiblePayjoinTransactionUsecase
  getVisiblePayjoinTransactionUsecase;
  late _MockPayjoinSessions payjoinSessions;
  late _MockSendSources loadSources;
  late _MockCreateSendSwapUsecase createSendSwapUsecase;
  late _MockGetSendSwapQuoteUsecase getSendSwapQuoteUsecase;
  late _MockCreateSendCrossChainSwapUsecase createSendCrossChainSwapUsecase;
  late _MockGetSendCrossChainQuoteUsecase getSendCrossChainQuoteUsecase;
  late _MockResolveLightningAddressUsecase resolveLightningAddressUsecase;
  late _MockLnurlPayLimitsRepository lnurlPayLimitsRepository;
  late _MockUpdateSendSwapPayinUsecase updateSendSwapPayinUsecase;
  late _MockWatchSendSwapUsecase watchSendSwapUsecase;
  late _MockGetSwapLimitsAndFeesUsecase getSwapLimitsAndFeesUsecase;
  late _MockCreateBitcoinToLiquidSwapUsecase createBitcoinToLiquidSwapUsecase;
  late _MockCreateLiquidToBitcoinSwapUsecase createLiquidToBitcoinSwapUsecase;
  late _MockSignBitcoinTxUsecase signBitcoinTxUsecase;
  late _MockSignLiquidTxUsecase signLiquidTxUsecase;
  late _MockBroadcastBitcoinTransactionUsecase broadcastBitcoinTxUsecase;
  late _MockBroadcastLiquidTransactionUsecase broadcastLiquidTxUsecase;
  late _MockCalculateLiquidAbsoluteFeesUsecase
  calculateLiquidAbsoluteFeesUsecase;
  late _MockCalculateLiquidPsetSizeUsecase calculateLiquidPsetSizeUsecase;
  late _MockWatchWalletTransactionByTxIdUsecase
  watchWalletTransactionByTxIdUsecase;
  late _MockCalculateBitcoinAbsoluteFeesUsecase
  calculateBitcoinAbsoluteFeesUsecase;
  late _MockVerifyChainSwapAmountSendUsecase verifyChainSwapAmountSendUsecase;
  late _MockVerifyExchangePayinUsecase verifyExchangePayinUsecase;
  late _MockPreviewBitcoinFeeUsecase previewBitcoinFeeUsecase;
  late _MockPreviewBitcoinFeePresetsUsecase previewBitcoinFeePresetsUsecase;
  late _MockConsolidation consolidation;
  late _MockGetSendPayjoinEnabledUsecase getSendPayjoinEnabledUsecase;
  late _MockVerifySignedTxUsecase verifySignedTxUsecase;
  late _MockGetSendSwapRouteUsecase getSendSwapRouteUsecase;
  late _MockCreateBoltzSendSwapUsecase createBoltzSendSwapUsecase;
  late _MockRecordSwapLockupUsecase recordSwapLockupUsecase;
  late _MockRecordPendingSwapLockupUsecase recordPendingLockup;
  late _MockDropPendingSwapLockupUsecase dropPendingLockup;
  late _MockWatchSwapUsecase watchSwapUsecase;

  late StreamController<PayjoinSession> payjoinEvents;

  _TestableSendCubit buildCubit({
    DetectBitcoinStringUsecase? detector,
    PrepareInternalRecipientUsecase? prepareInternalRecipientUsecase,
    Send? amountQuotes,
    SendSource? wallet,
    Set<Outpoint> initialSweepOutpoints = const {},
    Set<Outpoint> initialSelectedOutpoints = const {},
    Future<PaymentRequest> Function(String)? parsePaymentRequest,
    WatchWalletRevisionsUsecase? watchWalletRevisionsUsecase,
    bool isSpMode = false,
    String spWalletLabel = '',
    ValidateSpAmountForSendUsecase? validateSpAmountForSendUsecase,
    GetSpNetworkForSendUsecase? getSpNetworkForSendUsecase,
    RefreshSpWalletForSendUsecase? refreshSpWalletForSendUsecase,
    PrepareSpPaymentForSendUsecase? prepareSpPaymentForSendUsecase,
    SendSpPaymentForSendUsecase? sendSpPaymentForSendUsecase,
    ValidateSpRecipientForSendUsecase? validateSpRecipientForSendUsecase,
    GetAdoptablePayjoinSenderUsecase? adoptPayjoinSender,
  }) {
    if (wallet != null) {
      when(() => loadSources.read(wallet.id))
          .thenAnswer((_) async => Ok(wallet));
    }
    late final _TestableSendCubit flow;
    flow = _TestableSendCubit(
      prepareInternalRecipientUsecase: prepareInternalRecipientUsecase,
      readAmountQuotes: amountQuotes?.amountQuotes,
      watchWalletRevisionsUsecase: watchWalletRevisionsUsecase,
      mode: isSpMode
          ? SendModeSp(walletLabel: spWalletLabel)
          : const SendModeBitcoin(),
      walletKey: wallet?.key,
      initialSweepOutpoints: initialSweepOutpoints,
      initialSelectedOutpoints: initialSelectedOutpoints,
      loadSendLabelSuggestions: LoadSendLabelSuggestionsUsecase(labelsFacade),
      storeSendTransactionLabel: StoreSendTransactionLabelUsecase(labelsFacade),
      bestWalletUsecase: bestWalletUsecase,
      detectBitcoinStringUsecase: detector ?? detectBitcoinStringUsecase,
      loadPreferencesUsecase: LoadSendDisplayPreferencesUsecase(
        getSettingsUsecase,
      ),
      readExchangeRate: send.exchangeRate,
      loadNetworkFeesUsecase: LoadSendNetworkFeesUsecase(fees: feeEstimates),
      loadCoins: LoadSendCoinsUsecase(coins),
      spend: SendSpendTestDouble(
        read: () => flow.state,
        prepare: prepareBitcoinSendUsecase,
        sign: signBitcoinTxUsecase,
        broadcast: broadcastBitcoinTxUsecase,
        fees: calculateBitcoinAbsoluteFeesUsecase,
        preview: previewBitcoinFeeUsecase,
        presets: previewBitcoinFeePresetsUsecase,
        verify: verifySignedTxUsecase,
        prepareLiquidUsecase: prepareLiquidSendUsecase,
        liquidFeesUsecase: calculateLiquidAbsoluteFeesUsecase,
        signLiquidUsecase: signLiquidTxUsecase,
        broadcastLiquidUsecase: broadcastLiquidTxUsecase,
        liquidSizeUsecase: calculateLiquidPsetSizeUsecase,
      ),
      validateBitcoinSelectionUsecase: validateBitcoinSelectionUsecase,
      sendWithPayjoinUsecase: sendWithPayjoinUsecase,
      watchPayjoinUsecase: watchPayjoinUsecase,
      getAdoptablePayjoinSenderUsecase:
          adoptPayjoinSender ?? getAdoptablePayjoinSenderUsecase,
      broadcastPayjoinOriginalUsecase: broadcastPayjoinOriginalUsecase,
      getVisiblePayjoinTransactionUsecase: getVisiblePayjoinTransactionUsecase,
      retryPayjoinProposalUsecase: retryPayjoinProposalUsecase,
      loadSources: loadSources,
      createSendSwapUsecase: createSendSwapUsecase,
      getSendSwapQuoteUsecase: getSendSwapQuoteUsecase,
      createSendCrossChainSwapUsecase: createSendCrossChainSwapUsecase,
      getSendCrossChainQuoteUsecase: getSendCrossChainQuoteUsecase,
      resolveLightningAddressUsecase: resolveLightningAddressUsecase,
      loadLnurlPayLimitsUsecase: LoadLnurlPayLimitsUsecase(
        lnurlPayLimitsRepository,
      ),
      updateSendSwapPayinUsecase: updateSendSwapPayinUsecase,
      watchSendSwapUsecase: watchSendSwapUsecase,
      watchSettlement: WatchSendSettlementUsecase(
        watchWalletTransactionByTxIdUsecase,
      ),
      verifyChainSwapAmountSendUsecase: verifyChainSwapAmountSendUsecase,
      verifyExchangePayinUsecase: verifyExchangePayinUsecase,
      consolidation: consolidation,
      getSendPayjoinEnabledUsecase: getSendPayjoinEnabledUsecase,
      validateSpRecipientForSendUsecase:
          validateSpRecipientForSendUsecase ??
          _MockValidateSpRecipientForSendUsecase(),
      validateSpAmountForSendUsecase:
          validateSpAmountForSendUsecase ??
          _MockValidateSpAmountForSendUsecase(),
      getSpNetworkForSendUsecase:
          getSpNetworkForSendUsecase ?? _spNetworkStub(),
      prepareSpPaymentForSendUsecase:
          prepareSpPaymentForSendUsecase ??
          _MockPrepareSpPaymentForSendUsecase(),
      sendSpPaymentForSendUsecase:
          sendSpPaymentForSendUsecase ?? _MockSendSpPaymentForSendUsecase(),
      refreshSpWalletForSendUsecase:
          refreshSpWalletForSendUsecase ?? _MockRefreshSpWalletForSendUsecase(),
      resolveSelectedInputsUsecase: ResolveSelectedInputsUsecase(
        payjoinSessions,
      ),
      validateCoinControlPaymentRequestUsecase:
          ValidateCoinControlPaymentRequestUsecase(),
      getSendSwapRouteUsecase: getSendSwapRouteUsecase,
      createBoltzSendSwapUsecase: createBoltzSendSwapUsecase,
      recordSwapLockupUsecase: recordSwapLockupUsecase,
      recordPendingSwapLockupUsecase: recordPendingLockup,
      dropPendingSwapLockupUsecase: dropPendingLockup,
      watchSwapUsecase: watchSwapUsecase,
      getSwapLimitsAndFeesUsecase: getSwapLimitsAndFeesUsecase,
      createBitcoinToLiquidSwapUsecase: createBitcoinToLiquidSwapUsecase,
      createLiquidToBitcoinSwapUsecase: createLiquidToBitcoinSwapUsecase,
      parsePaymentRequest: parsePaymentRequest,
    );
    return flow;
  }

  /// Precondition state that makes [SendState.willAttemptPayjoin] true and
  /// gives `signTransaction` everything its bitcoin payjoin branch reads:
  /// a local-signing bitcoin wallet, a BIP21 request carrying a `pj`
  /// endpoint, payjoin enabled, not a self-send, an unsigned PSBT, a
  /// confirmed amount and a relative fee. [label] is the user's typed note.
  SendState payjoinReadyState({String label = ''}) => SendState(
    step: SendStep.confirm,
    sendType: SendType.bitcoin,
    selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
    paymentRequest: _payjoinBip21(),
    payjoinGloballyEnabled: true,
    isToSelf: false,
    unsignedPsbt: 'cHNidP8=',
    confirmedAmountSat: 50000,
    label: label,
    selectedFeeOption: FeeSelection.custom,
    customFee: NetworkFee.relativeFromSatPerVbyte(2),
  );

  setUpAll(() {
    registerFallbackValue(
      SpendFixtures.preparedBitcoin(unsignedPsbt: '', fee: Sats.zero),
    );

    registerFallbackValue(BitcoinNetwork.mainnet);
    registerFallbackValue(const boltz.ToWallet(''));
    registerFallbackValue(_FakeNewLabel());
    registerFallbackValue(_bitcoinLocalWallet());
    registerFallbackValue(BigInt.zero);
    registerFallbackValue(Sats.zero);
    registerFallbackValue(
      SilentTxDraft(
        id: 'fallback',
        inputs: const [],
        outputs: const [],
        feeSat: Sats.zero,
        changeSat: Sats.zero,
      ),
    );
    registerFallbackValue(<SilentRecipient>[]);
    registerFallbackValue(
      const PaymentRequest.bolt11(
        invoice: 'fallback',
        amountSat: 0,
        paymentHash: '',
        expiresAt: 0,
        isTestnet: false,
      ) as Bolt11PaymentRequest,
    );
    registerFallbackValue(
      boltz.Swap.lnSend(
        id: 'fallback0001',
        keyIndex: 0,
        type: boltz.SwapType.bitcoinToLightning,
        status: boltz.SwapStatus.pending,
        network: BitcoinNetwork.mainnet,
        creationTime: DateTime.utc(2026),
        sendWalletId: 'w1',
        invoice: 'fallback',
        paymentAddress: 'fallback',
        paymentAmount: 0,
      ),
    );
    registerFallbackValue(
      const PaymentRequest.bitcoin(address: 'fallback', isTestnet: true),
    );
    // For any(named: 'feeRate') on the prepare-send stubs.
    registerFallbackValue(NetworkFee.relativeFromSatPerVbyte(1));
    registerFallbackValue(<BitcoinTransactionRecipient>[]);
  });

  setUp(() {
    retryPayjoinProposalUsecase = _MockRetryPayjoinProposalUsecase();
    labelsFacade = _MockLabels();
    bestWalletUsecase = _MockSelectBestWalletUsecase();
    detectBitcoinStringUsecase = _MockDetectBitcoinStringUsecase();
    getSettingsUsecase = _MockPreferences();
    send = _MockSend();
    feeEstimates = _MockFees();
    coins = _MockCoins();
    prepareBitcoinSendUsecase = _MockPrepareBitcoinSendUsecase();
    validateBitcoinSelectionUsecase = _MockValidateBitcoinSelectionUsecase();
    when(
      () => validateBitcoinSelectionUsecase.execute(
        walletId: any(named: 'walletId'),
        selectedInputs: any(named: 'selectedInputs'),
      ),
    ).thenAnswer((_) async => const Ok(null));
    prepareLiquidSendUsecase = _MockPrepareLiquidSendUsecase();
    sendWithPayjoinUsecase = _MockSendWithPayjoinUsecase();
    watchPayjoinUsecase = _MockWatchPayjoinUsecase();
    getAdoptablePayjoinSenderUsecase = _MockGetAdoptablePayjoinSenderUsecase();
    when(
      () => getAdoptablePayjoinSenderUsecase.execute(
        network: any(named: 'network'),
        requestUri: any(named: 'requestUri'),
        walletId: any(named: 'walletId'),
        amountSat: any(named: 'amountSat'),
        expectedOriginalTxId: any(named: 'expectedOriginalTxId'),
      ),
    ).thenAnswer((_) async => null);
    broadcastPayjoinOriginalUsecase = _MockBroadcastPayjoinOriginalUsecase();
    when(() => broadcastPayjoinOriginalUsecase.execute(any()))
        .thenAnswer((_) async => null);
    getVisiblePayjoinTransactionUsecase =
        _MockGetVisiblePayjoinTransactionUsecase();
    when(() => getVisiblePayjoinTransactionUsecase.execute(any()))
        .thenAnswer((_) async => null);
    payjoinSessions = _MockPayjoinSessions();
    loadSources = _MockSendSources();
    createSendSwapUsecase = _MockCreateSendSwapUsecase();
    getSendSwapQuoteUsecase = _MockGetSendSwapQuoteUsecase();
    createSendCrossChainSwapUsecase = _MockCreateSendCrossChainSwapUsecase();
    getSendCrossChainQuoteUsecase = _MockGetSendCrossChainQuoteUsecase();
    resolveLightningAddressUsecase = _MockResolveLightningAddressUsecase();
    lnurlPayLimitsRepository = _MockLnurlPayLimitsRepository();
    when(() => lnurlPayLimitsRepository.read(any()))
        .thenAnswer((_) async => Ok(_lnurlLimits(1000, 1000000000)));
    updateSendSwapPayinUsecase = _MockUpdateSendSwapPayinUsecase();
    watchSendSwapUsecase = _MockWatchSendSwapUsecase();
    getSwapLimitsAndFeesUsecase = _MockGetSwapLimitsAndFeesUsecase();
    createBitcoinToLiquidSwapUsecase = _MockCreateBitcoinToLiquidSwapUsecase();
    createLiquidToBitcoinSwapUsecase = _MockCreateLiquidToBitcoinSwapUsecase();
    signBitcoinTxUsecase = _MockSignBitcoinTxUsecase();
    signLiquidTxUsecase = _MockSignLiquidTxUsecase();
    broadcastBitcoinTxUsecase = _MockBroadcastBitcoinTransactionUsecase();
    broadcastLiquidTxUsecase = _MockBroadcastLiquidTransactionUsecase();
    calculateLiquidAbsoluteFeesUsecase =
        _MockCalculateLiquidAbsoluteFeesUsecase();
    calculateLiquidPsetSizeUsecase = _MockCalculateLiquidPsetSizeUsecase();
    when(
      () =>
          calculateLiquidAbsoluteFeesUsecase.execute(pset: any(named: 'pset')),
    ).thenAnswer((_) async => 0);
    when(() => calculateLiquidPsetSizeUsecase.execute(pset: any(named: 'pset')))
        .thenAnswer((_) async => const Ok(1));
    watchWalletTransactionByTxIdUsecase =
        _MockWatchWalletTransactionByTxIdUsecase();
    // A settled Payjoin starts the by-txid watcher on its own transaction.
    when(
      () => watchWalletTransactionByTxIdUsecase.watchWalletTransactionByTxId(
        walletId: any(named: 'walletId'),
        txId: any(named: 'txId'),
      ),
    ).thenAnswer((_) => const Stream.empty());
    calculateBitcoinAbsoluteFeesUsecase =
        _MockCalculateBitcoinAbsoluteFeesUsecase();
    verifyChainSwapAmountSendUsecase = _MockVerifyChainSwapAmountSendUsecase();
    verifyExchangePayinUsecase = _MockVerifyExchangePayinUsecase();
    previewBitcoinFeeUsecase = _MockPreviewBitcoinFeeUsecase();
    previewBitcoinFeePresetsUsecase = _MockPreviewBitcoinFeePresetsUsecase();
    consolidation = _MockConsolidation();
    getSendPayjoinEnabledUsecase = _MockGetSendPayjoinEnabledUsecase();
    verifySignedTxUsecase = _MockVerifySignedTxUsecase();
    getSendSwapRouteUsecase = _MockGetSendSwapRouteUsecase();
    createBoltzSendSwapUsecase = _MockCreateBoltzSendSwapUsecase();
    recordSwapLockupUsecase = _MockRecordSwapLockupUsecase();
    recordPendingLockup = _MockRecordPendingSwapLockupUsecase();
    dropPendingLockup = _MockDropPendingSwapLockupUsecase();
    when(() => dropPendingLockup.execute(any()))
        .thenAnswer((_) async => const Ok(null));
    watchSwapUsecase = _MockWatchSwapUsecase();
    when(() => getSendSwapRouteUsecase.execute())
        .thenAnswer((_) async => SwapRoute.exchange);
    when(() => watchSwapUsecase.execute(any())).thenAnswer(
      (_) => const Stream<Result<boltz.Swap, boltz.SwapsFailure>>.empty(),
    );
    // A hardware signer that returns what it was asked to sign: the default
    // is acceptance, tests that need a tampered device re-stub it.
    when(
      () => verifySignedTxUsecase.execute(
        unsignedPsbt: any(named: 'unsignedPsbt'),
        signedTransaction: any(named: 'signedTransaction'),
      ),
    ).thenAnswer((_) async => const Ok<void, SendFailure>(null));

    payjoinEvents = StreamController<PayjoinSession>.broadcast();

    // Benign default stubs for everything the payjoin branch (or its
    // aftermath) touches.
    when(
      () => watchPayjoinUsecase.execute(
        ids: any(named: 'ids'),
        network: any(named: 'network'),
      ),
    ).thenAnswer(
      (_) => payjoinEvents.stream.map(Ok<PayjoinSession, SendFailure>.new),
    );
    when(
      () => payjoinSessions.reservedOutpoints(network: any(named: 'network')),
    ).thenAnswer((_) async => const Ok(<Outpoint>{}));
    when(() => loadSources.read(any(), sync: any(named: 'sync')))
        .thenAnswer((_) async => Ok(_bitcoinLocalWallet()));
    when(() => labelsFacade.store(any())).thenAnswer(
      (_) async => Ok<Label, LabelFailure>(
        Label(
          id: 1,
          type: LabelType.transaction,
          label: 'note',
          reference: 'txid',
        ),
      ),
    );
  });

  tearDown(() async {
    await payjoinEvents.close();
  });

  registerSendQrNetworkRegression(
    buildCubit: (detector) {
      when(
        () => bestWalletUsecase.execute(
          wallets: any(named: 'wallets'),
          request: any(named: 'request'),
          amountSat: any(named: 'amountSat'),
        ),
      ).thenReturn(const Err(SendInsufficientBalanceFailure()));
      return buildCubit(detector: detector);
    },
    verifyNoProgression: () {
      verifyZeroInteractions(bestWalletUsecase);
      verifyZeroInteractions(feeEstimates);
      verifyZeroInteractions(prepareBitcoinSendUsecase);
      verifyZeroInteractions(prepareLiquidSendUsecase);
    },
  );

  /// Drives the real `signTransaction` so `_watchPayjoin` gets armed against
  /// the mocked [watchPayjoinUsecase] stream, then returns the cubit.
  Future<_TestableSendCubit> armWatcher(
    _TestableSendCubit cubit, {
    String label = '',
  }) async {
    when(
      () => sendWithPayjoinUsecase.execute(
        walletId: any(named: 'walletId'),
        network: any(named: 'network'),
        bip21: any(named: 'bip21'),
        prepared: any(named: 'prepared'),
        amountSat: any(named: 'amountSat'),
        networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
      ),
    ).thenAnswer(
      (_) async => Ok<PayjoinSenderSession, SendFailure>(
        _sender(status: PayjoinStatus.requested),
      ),
    );

    cubit.setStateForTest(payjoinReadyState(label: label));
    await cubit.signTransaction();
    return cubit;
  }

  group('first Send fee load', () {
    for (final selection in [
      FeeSelection.fastest,
      FeeSelection.slow,
      FeeSelection.custom,
    ]) {
      test(
        'preserves ${selection.name} chosen before wallet selection',
        () async {
          final wallet = _bitcoinLocalWallet();
          final fees = _feeOptions();
          const custom = RelativeFee(750);
          when(() => coins.load(walletId: wallet.id))
              .thenAnswer((_) async => Ok(const []));
          when(() => loadSources.watchFinished(wallet.key)).thenAnswer(
            (_) => const Stream<Result<SendSource?, SendFailure>>.empty(),
          );
          when(() => feeEstimates.estimate(any()))
              .thenAnswer((_) async => Ok(fees));

          final cubit = buildCubit();
          addTearDown(cubit.close);
          expect(cubit.state.selectedWallet, isNull);
          expect(cubit.state.bitcoinFeesList, isNull);

          if (selection == FeeSelection.slow) {
            await cubit.feeOptionSelected(selection);
          } else if (selection == FeeSelection.custom) {
            await cubit.customFeesChanged(custom);
          }
          expect(cubit.state.selectedFeeOption, selection);

          await cubit.updateSelectedWallet(wallet);
          expect(cubit.state.bitcoinFeesList, isNull);
          await cubit.loadFees();

          expect(cubit.state.failure, isNull);
          expect(cubit.state.bitcoinFeesList, fees);
          expect(cubit.state.selectedFeeOption, selection);
          expect(cubit.state.selectedFee, switch (selection) {
            FeeSelection.fastest => fees.fastest,
            FeeSelection.slow => fees.slow,
            FeeSelection.custom => custom,
            FeeSelection.economic => fees.economic,
          });
        },
      );
    }
  });

  test(
    'commits a custom fee before a wallet without a build failure',
    () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      const custom = RelativeFee(750);
      expect(cubit.state.selectedWallet, isNull);

      await cubit.customFeesChanged(custom);

      expect(cubit.state.selectedFeeOption, FeeSelection.custom);
      expect(cubit.state.selectedFee, custom);
      expect(cubit.state.failure, isNull);
      expect(cubit.state.buildingTransaction, isFalse);
      verifyZeroInteractions(coins);
      verifyZeroInteractions(prepareBitcoinSendUsecase);
    },
  );

  group('mono MAX preview', () {
    _TestableSendCubit startMono() {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          step: SendStep.amount,
          selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
          paymentRequest: const PaymentRequest.bitcoin(
            address: 'bc1qfixture',
            isTestnet: false,
          ),
          amount: '10000',
          inputAmountCurrencyCode: 'sats',
          bitcoinFeesList: _feeOptions(),
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qfixture',
              amount: '10000',
              receivesRemainder: false,
              isValid: true,
            ),
          ],
        ),
      );
      return cubit;
    }

    const slot = BitcoinFeePreviewSlot(
      feeSat: 200,
      txSize: 140,
      unsignedPsbt: 'mono-max-preview',
      recipientAmountsSat: [99800],
    );
    void stubPreview(Future<BitcoinFeePreviewSlot> Function() result) {
      when(
        () => previewBitcoinFeeUsecase.execute(
          walletId: any(named: 'walletId'),
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: any(named: 'replaceByFee'),
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: any(named: 'selectedOnly'),
        ),
      ).thenAnswer((_) => result());
    }

    test('reads real drain facts without applying MAX', () async {
      final cubit = startMono();
      final before = cubit.state;
      stubPreview(() async => slot);
      final preview = await cubit.previewMonoMax();
      expect(preview?.recipientSat, 99800);
      expect(preview?.availableSat, 100000);
      expect(cubit.state, before);
      expect(cubit.state.isMaxSend, isFalse);
    });
    test('discards a late preview after the payment changes', () async {
      final cubit = startMono();
      final pending = Completer<BitcoinFeePreviewSlot>();
      stubPreview(() => pending.future);
      final result = cubit.previewMonoMax();
      cubit.setStateForTest(cubit.state.copyWith(amount: '20000'));
      pending.complete(slot);
      expect(await result, isNull);
      expect(cubit.state.isMaxSend, isFalse);
    });
    test('explicit acceptance reuses the exact preview PSBT', () async {
      final cubit = startMono();
      stubPreview(() async => slot);
      final preview = await cubit.previewMonoMax();
      expect(preview, isNotNull);
      if (preview == null) return;
      expect(await cubit.acceptMonoMax(preview), isTrue);
      expect(cubit.state.isMaxSend, isTrue);
      expect(cubit.preparedMaxAmountSat, 99800);
      expect(
        cubit.state.feePreviewCache
            .slotFor(cubit.state.selectedFeeOption)
            .unsignedPsbt,
        'mono-max-preview',
      );
    });
    test(
      'restores a real MAX preview after cancelling an edited custom fee',
      () async {
        final cubit = startMono();
        stubPreview(() async => slot);
        final preview = await cubit.previewMonoMax();
        expect(preview, isNotNull);
        if (preview == null) return;
        expect(await cubit.acceptMonoMax(preview), isTrue);
        cubit.armCustomFee(const RelativeFee(1000));
        cubit.disarmCustomFee();
        cubit.clearBitcoinFeePreviews();
        expect(cubit.preparedMaxAmountSat, isNull);
        cubit.refreshMonoPreview();
        await Future<void>.delayed(const Duration(milliseconds: 450));
        expect(cubit.preparedMaxAmountSat, 99800);
      },
    );
    test('rejects acceptance after an RBF change', () async {
      final cubit = startMono();
      stubPreview(() async => slot);
      final preview = await cubit.previewMonoMax();
      expect(preview, isNotNull);
      if (preview == null) return;
      cubit.setStateForTest(
        cubit.state.copyWith(replaceByFee: !cubit.state.replaceByFee),
      );
      expect(await cubit.acceptMonoMax(preview), isFalse);
      expect(cubit.state.isMaxSend, isFalse);
    });
  });

  test(
    'a fixed primary request replaces the previous fiat conversion',
    () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          amountConversion: SendAmountConversion(
            enteredText: '31.25',
            currencyCode: 'CAD',
            rate: 125000,
            quotedAt: DateTime.utc(2026),
            sats: Sats.fromInt(25000),
          ),
        ),
      );
      when(() => detectBitcoinStringUsecase.execute(data: 'bitcoin:fixture'))
          .thenAnswer(
            (_) async => const PaymentRequest.bip21(
              network: BitcoinNetwork.mainnet,
              uri: 'bitcoin:fixture?amount=0.00001',
              address: 'bc1qfixture',
              amountSat: 1000,
            ),
          );
      await cubit.onChangedText('bitcoin:fixture');
      expect(cubit.state.paymentRequest?.amountSat, 1000);
      expect(cubit.state.amountConversion, isNull);
    },
  );

  test(
    'a fiat amount beyond the protocol limit cannot reuse the previous amount',
    () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        const SendState(amount: '10000', inputAmountCurrencyCode: 'sats'),
      );
      cubit.amountEntryChanged(
        sats: BigInt.from(3000000000000000),
        currencyCode: 'USD',
        text: '3000000000000',
        rate: 100000,
        quotedAt: DateTime.utc(2026),
        isValid: true,
        isEdit: true,
      );
      expect(cubit.state.hasValidAmountEntry, isFalse);
      expect(cubit.state.failure, isA<SendAmountOutOfBoundsFailure>());
    },
  );

  test('returning from confirmation refreshes the fiat quotes', () async {
    final quotes = _MockSend();
    when(quotes.amountQuotes).thenAnswer((_) async => const Ok({}));
    final cubit = buildCubit(amountQuotes: quotes);
    addTearDown(cubit.close);
    cubit.setStateForTest(
      const SendState(step: SendStep.confirm, amountConfirmedClicked: true),
    );
    cubit.backClicked();
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.step, SendStep.amount);
    verify(quotes.amountQuotes).called(1);
  });

  test('Max discards the previous typed fiat conversion', () async {
    final cubit = buildCubit();
    addTearDown(cubit.close);
    final wallet = _bitcoinLocalWallet();
    final conversion = SendAmountConversion(
      enteredText: '31.25',
      currencyCode: 'CAD',
      rate: 125000,
      quotedAt: DateTime.utc(2026),
      sats: Sats.fromInt(25000),
    );
    cubit.setStateForTest(
      SendState(
        selectedWallet: SendWalletBitcoin(wallet),
        paymentRequest: const PaymentRequest.bitcoin(
          address: 'bc1qfixture',
          isTestnet: false,
        ),
        amount: '25000',
        inputAmountCurrencyCode: 'sats',
        amountConversion: conversion,
        recipientDrafts: const [
          (
            id: 0,
            address: 'bc1qfixture',
            amount: '25000',
            receivesRemainder: false,
            isValid: true,
          ),
        ],
      ),
    );
    await cubit.amountChanged(isMax: true);
    expect(cubit.state.amountConversion, isNull);
  });

  test(
    'representation and price loss preserve sats but block confirmation',
    () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final at = DateTime.utc(2026, 11, 19, 14, 32);
      final conversion = SendAmountConversion(
        enteredText: '31.25',
        currencyCode: 'CAD',
        rate: 125000,
        quotedAt: at,
        sats: Sats.fromInt(25000),
      );
      cubit.setStateForTest(
        SendState(
          amount: '25000',
          inputAmountCurrencyCode: 'sats',
          amountConversion: conversion,
        ),
      );
      cubit.amountEntryChanged(
        sats: BigInt.from(25000),
        currencyCode: 'BTC',
        text: '0.00025',
        rate: null,
        quotedAt: null,
        isValid: true,
        isEdit: false,
      );
      expect(cubit.state.inputAmountSat, 25000);
      expect(cubit.state.amountConversion, same(conversion));
      cubit.amountEntryChanged(
        sats: BigInt.from(25000),
        currencyCode: 'CAD',
        text: '31.25',
        rate: null,
        quotedAt: null,
        isValid: false,
        isEdit: false,
      );
      await cubit.onAmountConfirmed();
      expect(cubit.state.amountConfirmedClicked, isFalse);
      expect(cubit.state.confirmedAmountSat, isNull);
      expect(cubit.state.inputAmountSat, 25000);
      verifyZeroInteractions(prepareBitcoinSendUsecase);
    },
  );

  test(
    'signing without a selected wallet reports an explicit missing context',
    () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.signTransaction();
      expect(cubit.state.failure, isA<SendTransactionConfirmationFailure>());
      expect(cubit.state.failure?.logMessage, 'No wallet selected');
      expect(cubit.state.signingTransaction, isFalse);
    },
  );

  void stubSweepLoad({
    required SendSource wallet,
    required List<WalletUtxo> utxos,
  }) {
    when(() => loadSources.execute()).thenAnswer((_) async => Ok([wallet]));
    when(() => getSettingsUsecase.fetch()).thenAnswer(
      (_) async => Ok(
        const SettingsEntity(
          environment: Environment.mainnet,
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
        ),
      ),
    );
    when(() => getSendPayjoinEnabledUsecase.execute())
        .thenAnswer((_) async => true);
    when(() => send.exchangeRate(currencyCode: any(named: 'currencyCode')))
        .thenAnswer((_) async => const Ok(50000.0));
    when(() => coins.load(walletId: wallet.id))
        .thenAnswer((_) async => Ok(utxos));
    when(() => loadSources.watchFinished(wallet.key))
        .thenAnswer((_) => const Stream.empty());
    when(() => feeEstimates.estimate(any()))
        .thenAnswer((_) async => Ok(_sweepFeeOptions));
  }

  group('incoming payment link', () {
    const raw =
        'bitcoin:tb1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3apj6d3?amount=0.001';
    const recipient = 'tb1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3apj6d3';
    const request = PaymentRequest.bip21(
      uri: raw,
      address: recipient,
      network: BitcoinNetwork.testnet,
      amountSat: 100000,
    );

    setUp(() {
      stubSweepLoad(wallet: _bitcoinLocalWallet(), utxos: const []);
      when(() => detectBitcoinStringUsecase.execute(data: raw))
          .thenAnswer((_) async => request);
    });

    void expectNoPaymentActivity() {
      verifyZeroInteractions(bestWalletUsecase);
      verifyZeroInteractions(lnurlPayLimitsRepository);
      verifyZeroInteractions(resolveLightningAddressUsecase);
      verifyZeroInteractions(prepareBitcoinSendUsecase);
      verifyZeroInteractions(prepareLiquidSendUsecase);
      verifyZeroInteractions(signBitcoinTxUsecase);
      verifyZeroInteractions(signLiquidTxUsecase);
      verifyZeroInteractions(broadcastBitcoinTxUsecase);
      verifyZeroInteractions(broadcastLiquidTxUsecase);
      verifyZeroInteractions(sendWithPayjoinUsecase);
      verifyZeroInteractions(createSendSwapUsecase);
    }

    test(
      'has the same recipient state as paste and does not continue',
      () async {
        final linked = buildCubit();
        final pasted = buildCubit();
        addTearDown(linked.close);
        addTearDown(pasted.close);
        await linked.loadWalletWithRatesAndFees(
          claimInitialRecipient: () => (
            input: raw,
            selectedRequest: null,
            recheckRail: null,
            admitPublication: () => true,
            abandon: () {},
          ),
        );
        await pasted.loadWalletWithRatesAndFees();
        await pasted.onChangedText(raw);
        expect(linked.state, pasted.state);
        expect(linked.state.step, SendStep.address);
        expect(linked.state.paymentRequest?.amountSat, 100000);
        expect(linked.state.paymentRequestAddress, recipient);
        expectNoPaymentActivity();
      },
    );

    test('LNURL prefill does not fetch limits or an invoice', () async {
      const link = 'lightning:alice@example.invalid';
      const lnRequest = PaymentRequest.lnAddress(
        address: 'alice@example.invalid',
      );
      when(() => detectBitcoinStringUsecase.execute(data: link))
          .thenAnswer((_) async => lnRequest);
      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees(
        claimInitialRecipient: () => (
          input: link,
          selectedRequest: null,
          recheckRail: null,
          admitPublication: () => true,
          abandon: () {},
        ),
      );
      expect(cubit.state.step, SendStep.address);
      expect(cubit.state.paymentRequest, lnRequest);
      expectNoPaymentActivity();
    });

    test('manual edits win even when the input is cleared before loading completes', () async {
      final wallets = Completer<Result<List<SendSource>, SendFailure>>();
      when(() => loadSources.execute()).thenAnswer((_) => wallets.future);
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final loading = cubit.loadWalletWithRatesAndFees(
        claimInitialRecipient: () => fail('Do not claim after a manual edit'),
      );
      await cubit.onChangedText(raw);
      await cubit.onChangedText('');
      wallets.complete(Ok([_bitcoinLocalWallet()]));
      await loading;
      expect(cubit.state.copiedRawPaymentRequest, isEmpty);
      expect(cubit.state.paymentRequest, isNull);
      expectNoPaymentActivity();
    });

    test('an invalid external destination is never prefilled', () async {
      when(() => detectBitcoinStringUsecase.execute(data: raw))
          .thenThrow(const FormatException('Invalid destination'));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees(
        claimInitialRecipient: () => (
          input: raw,
          selectedRequest: null,
          recheckRail: null,
          admitPublication: () => true,
          abandon: () {},
        ),
      );
      expect(cubit.state.step, SendStep.address);
      expect(cubit.state.copiedRawPaymentRequest, isEmpty);
      expect(cubit.state.paymentRequest, isNull);
      expectNoPaymentActivity();
    });

    Future<
      ({
        GoRouter router,
        List<SendCubit> cubits,
        void Function([String]) deliver,
        void Function({required bool locked}) invalidate,
        void Function() close,
      })
    >
    mountLinkRoute(
      WidgetTester tester,
      PaymentLinkHostState Function(GoRouter router) readHost, {
      Silent? silent,
      TextScaler? scaler,
      OnEnter? onEnter,
      bool nested = false,
    }) async {
      final source = StreamController<String>(sync: true);
      final links = SendPaymentLinks.capture(source: source.stream);
      final cubits = <SendCubit>[];
      List<RouteBase> routeTable(List<RouteBase> routes) => nested
          ? [ShellRoute(builder: (_, _, child) => child, routes: routes)]
          : routes;
      final router = GoRouter(
        onEnter: (context, current, next, router) async {
          final decision = await onEnter?.call(context, current, next, router);
          if (decision is Block) return decision;
          return SendPaymentLinks.guardEntry(next);
        },
        observers: [links.observeNavigator()],
        routes: routeTable([
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('Wallet')),
          ),
          paymentRoute(
            createCubit: (_, walletLabel) {
              final cubit = buildCubit(
                isSpMode: walletLabel != null,
                spWalletLabel: walletLabel ?? '',
                refreshSpWalletForSendUsecase: silent == null
                    ? null
                    : RefreshSpWalletForSendUsecase(
                        silent,
                        GetSpNetworkForSendUsecase(silent),
                      ),
                getSpNetworkForSendUsecase: silent == null
                    ? null
                    : GetSpNetworkForSendUsecase(silent),
                validateSpRecipientForSendUsecase: silent == null
                    ? null
                    : ValidateSpRecipientForSendUsecase(silent),
              );
              cubits.add(cubit);
              return cubit;
            },
            createArkCubit: () => SendArkCubit(null),
            openSignedTransactionReader: (_, _, _) async => null,
            openHome: (_) {},
            openCoins: (_, _) {},
            orderUnderReview: (_) => const SizedBox.shrink(),
            successImage: MemoryImage(Uint8List(0)),
          ),
          GoRoute(
            path: '/other',
            builder: (_, _) => const Scaffold(body: Text('Other page')),
          ),
          GoRoute(
            path: '/latest',
            builder: (_, _) => const Scaffold(body: Text('Latest page')),
          ),
        ]),
      );
      // The harness simulates the same explicit invalidations as the shell.
      void updateAdmission({required bool locked}) {
        if (locked) {
          links.revokeDelivery();
        } else {
          links.discard();
        }
      }

      addTearDown(() {
        unawaited(links.close());
        unawaited(source.close());
        router.dispose();
      });
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: links.navigationConfig(router),
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: sendTestLocalizationsDelegates,
          builder: scaler == null
              ? null
              : (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: scaler),
                  child: child ?? const SizedBox.shrink(),
                ),
        ),
      );
      await tester.pumpAndSettle();
      links.attach(
        router: router,
        readHostState: () => readHost(router),
        silent: silent,
      );
      links.walletsReady();
      return (
        router: router,
        cubits: cubits,
        deliver: ([value = raw]) => source.add(value),
        invalidate: updateAdmission,
        close: () => unawaited(links.close()),
      );
    }

    group('Silent Payments link on the real Send route', () {
      const address =
          'tsp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3n';
      const link =
          'bitcoin:$recipient?sp=$address&amount=0.00012345&label=%0AExample';
      const available = SilentSendLinkAvailability.available;
      const absent = SilentSendLinkAvailability.absent;
      late _MockLinkSilent silent;

      setUpAll(() async {
        await BullSdk.init();
        final local = File('assets/fonts/GolosText.ttf');
        final font = local.existsSync()
            ? local
            : File('../../assets/fonts/GolosText.ttf');
        await (FontLoader('Golos Text')..addFont(
              Future.value(ByteData.sublistView(await font.readAsBytes())),
            ))
            .load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      tearDownAll(BullSdk.dispose);
      setUp(() {
        silent = _MockLinkSilent();
        when(() => silent.sendLinkConfigurationChanges)
            .thenAnswer((_) => const Stream.empty());
        when(() => silent.validateSendLink(address, BitcoinNetwork.testnet))
            .thenAnswer((_) async => const Ok(null));
        when(silent.network)
            .thenAnswer((_) async => const Ok(BitcoinNetwork.testnet));
        when(silent.refresh).thenAnswer(
          (_) async => Ok(
            SilentWallet(
              spAddress: '',
              network: BitcoinNetwork.testnet,
              balance: SilentBalance(
                confirmedSat: Sats.fromInt(100000),
                totalUnifiedSat: Sats.fromInt(100000),
              ),
              isScanning: false,
            ),
          ),
        );
      });

      PaymentLinkHostState host(GoRouter router) => (
        network: NetworkEnv.testnet,
        foreground: true,
        unlocked: true,
        navigationReady: true,
        homeVisible: !router.canPop(),
        waitingForUnlock: false,
      );

      for (final goElsewhere in [false, true]) {
        testWidgets(
          'accepted Send revoked before first frame ${goElsewhere ? 'preserves later navigation' : 'restores Home'}',
          (tester) async {
            final changes = StreamController<SilentSendLinkChange>.broadcast(
              sync: true,
            );
            addTearDown(() => unawaited(changes.close()));
            when(() => silent.sendLinkConfigurationChanges)
                .thenAnswer((_) => changes.stream);
            when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
                .thenAnswer((_) async => const Ok(available));
            final route = await mountLinkRoute(tester, host, silent: silent);
            var invalidated = false;
            route.router.routerDelegate.addListener(() {
              final latest = route
                  .router
                  .routerDelegate
                  .currentConfiguration
                  .lastOrNull
                  ?.route;
              if (invalidated || latest is! GoRoute || latest.path != '/send') {
                return;
              }
              invalidated = true;
              expect(route.cubits, isEmpty);
              if (goElsewhere) route.router.go('/other');
              changes.add(SilentSendLinkChange.revocation);
            });
            route.deliver(link);
            await tester.pumpAndSettle();
            expect(invalidated, isTrue);
            expect(route.cubits, isEmpty);
            verifyNever(silent.refresh);
            expect(
              find.text(goElsewhere ? 'Other page' : 'Wallet'),
              findsOneWidget,
            );
            route.close();
          },
        );
      }

      for (final (
            scenario,
            slowCover,
            systemBack,
            overtakeRestore,
            refuse,
            noop,
          )
          in [
            ('immediate cover guard', false, false, false, false, false),
            ('suspended cover guard', true, false, false, false, false),
            ('system Back inside a shell', false, true, false, false, false),
            (
              'user push overtakes restoration',
              false,
              false,
              true,
              false,
              false,
            ),
            (
              'refused push overtakes restoration',
              false,
              false,
              true,
              true,
              false,
            ),
            (
              'suspended refusal overtakes restoration',
              true,
              false,
              true,
              true,
              false,
            ),
            (
              'no-op restore overtakes restoration',
              false,
              false,
              true,
              false,
              true,
            ),
          ]) {
        testWidgets(
          'revoked Send cannot reappear under a newer push ($scenario)',
          (tester) async {
            final changes = StreamController<SilentSendLinkChange>.broadcast(
              sync: true,
            );
            addTearDown(() => unawaited(changes.close()));
            when(() => silent.sendLinkConfigurationChanges)
                .thenAnswer((_) => changes.stream);
            when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
                .thenAnswer((_) async => const Ok(available));
            final cover = Completer<void>();
            var refused = false;
            final route = await mountLinkRoute(
              tester,
              host,
              silent: silent,
              nested: systemBack,
              onEnter: (_, _, next, _) async {
                if (slowCover && next.uri.path == '/other') await cover.future;
                if (refuse && next.uri.path == '/other') {
                  refused = true;
                  return const Block.stop();
                }
                return const Allow();
              },
            );
            var requested = false;
            var overtook = false;
            Future<void>? userPush;
            if (overtakeRestore) {
              final provider = route.router.routeInformationProvider;
              provider.addListener(() {
                final state = provider.value.state;
                if (requested &&
                    !overtook &&
                    state is RouteInformationState &&
                    state.type == NavigatingType.restore) {
                  overtook = true;
                  if (noop) {
                    route.router.restore(
                      route.router.routerDelegate.currentConfiguration,
                    );
                  } else {
                    userPush = route.router.push<void>('/other');
                  }
                }
              });
            }
            route.router.routerDelegate.addListener(() {
              final latest = route
                  .router
                  .routerDelegate
                  .currentConfiguration
                  .lastOrNull
                  ?.route;
              if (requested || latest is! GoRoute || latest.path != '/send') {
                return;
              }
              requested = true;
              expect(route.cubits, isEmpty);
              if (!overtakeRestore) {
                userPush = route.router.push<void>('/other');
              }
              changes.add(SilentSendLinkChange.revocation);
            });
            route.deliver(link);
            await tester.pumpAndSettle();
            expect(requested, isTrue);
            expect(overtook, overtakeRestore);
            if (slowCover) {
              expect(find.text('Other page'), findsNothing);
              expect(route.cubits, isEmpty);
              cover.complete();
              await tester.pumpAndSettle();
            }
            expect(refused, refuse);
            if (refuse || noop) {
              expect(find.text('Other page'), findsNothing);
            } else {
              expect(find.text('Other page'), findsOneWidget);
              expect(route.cubits, isEmpty);
              verifyNever(silent.refresh);
              if (systemBack) {
                await tester.binding.handlePopRoute();
              } else {
                route.router.pop();
              }
              await tester.pumpAndSettle();
              await userPush;
            }
            expect(find.text('Wallet'), findsOneWidget);
            expect(route.router.canPop(), isFalse);
            expect(route.cubits, isEmpty);
            verifyNever(silent.refresh);
            route.close();
          },
        );
      }

      for (final refuseLatest in [false, true]) {
        testWidgets(
          'a stale refusal waits for the latest guard (${refuseLatest ? 'refused' : 'allowed'})',
          (tester) async {
            final changes = StreamController<SilentSendLinkChange>.broadcast(
              sync: true,
            );
            addTearDown(() => unawaited(changes.close()));
            when(() => silent.sendLinkConfigurationChanges)
                .thenAnswer((_) => changes.stream);
            when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
                .thenAnswer((_) async => const Ok(available));
            final older = Completer<void>();
            final newer = Completer<void>();
            var enteredLatest = false;
            final route = await mountLinkRoute(
              tester,
              host,
              silent: silent,
              onEnter: (_, _, next, _) async {
                switch (next.uri.path) {
                  case '/other':
                    await older.future;
                    return const Block.stop();
                  case '/latest':
                    enteredLatest = true;
                    await newer.future;
                    return refuseLatest ? const Block.stop() : const Allow();
                  default:
                    return const Allow();
                }
              },
            );
            final router = route.router;
            final provider = router.routeInformationProvider;
            final delegate = router.routerDelegate;
            RouteMatchList? retired;
            var restores = 0;
            provider.addListener(() {
              final state = provider.value.state;
              if (state is RouteInformationState &&
                  state.type == NavigatingType.restore &&
                  ++restores == 1) {
                unawaited(router.push<void>('/other'));
              }
            });
            delegate.addListener(() {
              final current = delegate.currentConfiguration;
              final latest = current.lastOrNull?.route;
              if (retired != null ||
                  latest is! GoRoute ||
                  latest.path != '/send') {
                return;
              }
              retired = current;
              changes.add(SilentSendLinkChange.revocation);
            });

            route.deliver(link);
            await tester.pumpAndSettle();
            expect(retired, isNotNull);
            expect(restores, 1);
            router.go('/latest');
            await tester.pumpAndSettle();
            expect(enteredLatest, isTrue);
            final latestRequest = provider.value;
            older.complete();
            await tester.pumpAndSettle();
            expect(delegate.currentConfiguration, same(retired));
            expect(provider.value, same(latestRequest));
            expect(restores, 1);
            expect(route.cubits, isEmpty);
            verifyNever(silent.refresh);

            newer.complete();
            await tester.pumpAndSettle();
            expect(
              find.text(refuseLatest ? 'Wallet' : 'Latest page'),
              findsOneWidget,
            );
            expect(find.text('Other page'), findsNothing);
            expect(restores, refuseLatest ? 2 : 1);
            expect(route.cubits, isEmpty);
            verifyNever(silent.refresh);
            route.close();
          },
        );
      }

      testWidgets(
        'an ordinary configuration reread during onEnter retries the same link once',
        (tester) async {
          final changes = StreamController<SilentSendLinkChange>.broadcast(
            sync: true,
          );
          addTearDown(() => unawaited(changes.close()));
          when(() => silent.sendLinkConfigurationChanges)
              .thenAnswer((_) => changes.stream);
          when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
              .thenAnswer((_) async => const Ok(available));
          final gate = Completer<void>();
          var entries = 0;
          late List<SendCubit> mounts;
          final route = await mountLinkRoute(
            tester,
            host,
            silent: silent,
            onEnter: (_, _, next, _) async {
              if (next.uri.path == '/send' && ++entries == 1) await gate.future;
              if (next.uri.path == '/send' && entries == 2) {
                expect(mounts, isEmpty);
                verifyNever(silent.refresh);
              }
              return const Allow();
            },
          );
          mounts = route.cubits;
          route.deliver(link);
          await tester.pumpAndSettle();
          expect(entries, 1);
          changes.add(SilentSendLinkChange.configuration);
          changes.add(SilentSendLinkChange.configuration);
          expect(route.cubits, isEmpty);
          verifyNever(silent.refresh);
          gate.complete();
          await tester.pumpAndSettle();
          expect(entries, 2);
          expect(mounts, hasLength(1));
          expect(route.cubits.single.state.paymentRequestAddress, address);
          verify(() => silent.validateSendLink(address, BitcoinNetwork.testnet))
              .called(2);
          verify(silent.refresh).called(1);
          route.close();
        },
      );

      testWidgets(
        'an ordinary configuration reread after acceptance removes only the unmounted Send',
        (tester) async {
          final changes = StreamController<SilentSendLinkChange>.broadcast(
            sync: true,
          );
          addTearDown(() => unawaited(changes.close()));
          when(() => silent.sendLinkConfigurationChanges)
              .thenAnswer((_) => changes.stream);
          when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
              .thenAnswer((_) async => const Ok(available));
          final route = await mountLinkRoute(tester, host, silent: silent);
          var changed = false;
          route.router.routerDelegate.addListener(() {
            final latest = route
                .router
                .routerDelegate
                .currentConfiguration
                .lastOrNull
                ?.route;
            if (changed || latest is! GoRoute || latest.path != '/send') return;
            changed = true;
            expect(route.cubits, isEmpty);
            changes.add(SilentSendLinkChange.configuration);
            changes.add(SilentSendLinkChange.configuration);
          });
          route.deliver(link);
          await tester.pumpAndSettle();
          expect(changed, isTrue);
          expect(route.cubits.single.state.paymentRequestAddress, address);
          verify(() => silent.validateSendLink(address, BitcoinNetwork.testnet))
              .called(2);
          verify(silent.refresh).called(1);
          route.close();
        },
      );

      for (final sp in [false, true]) {
        testWidgets(
          'configuration revision revokes ${sp ? 'SP' : 'fallback'} while entering Send',
          (tester) async {
            final changes = StreamController<SilentSendLinkChange>.broadcast(
              sync: true,
            );
            addTearDown(() => unawaited(changes.close()));
            when(() => silent.sendLinkConfigurationChanges)
                .thenAnswer((_) => changes.stream);
            var availability = sp ? available : absent;
            var inconclusive = false;
            when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
                .thenAnswer(
                  (_) async => inconclusive
                      ? const Err(SilentSessionBusy('configuration reread'))
                      : Ok(availability),
                );
            final suspended = Completer<void>();
            var entered = false;
            var navigationReady = true;
            final route = await mountLinkRoute(
              tester,
              (router) => (
                network: host(router).network,
                foreground: true,
                unlocked: true,
                navigationReady: navigationReady,
                homeVisible: host(router).homeVisible,
                waitingForUnlock: false,
              ),
              silent: silent,
              onEnter: (_, _, next, _) async {
                if (next.uri.path == '/send' && !entered) {
                  entered = true;
                  await suspended.future;
                }
                return const Allow();
              },
            );
            route.deliver(link);
            await tester.pumpAndSettle();
            expect(entered, isTrue);
            expect(route.cubits, isEmpty);
            // SP becomes absent; a chosen Bitcoin fallback becomes inconclusive.
            inconclusive = !sp;
            availability = absent;
            // Deliver the synchronous observation before the host publishes
            // navigation readiness. The opaque route right must stand on its own.
            navigationReady = false;
            changes.add(SilentSendLinkChange.configuration);
            navigationReady = true;
            suspended.complete();
            await tester.pumpAndSettle();
            expect(route.cubits, isEmpty);
            verifyNever(silent.refresh);
            expect(find.text('Wallet'), findsOneWidget);
            inconclusive = false;
            availability = sp ? absent : available;
            changes.add(SilentSendLinkChange.configuration);
            await tester.pumpAndSettle();
            expect(
              route.cubits,
              isEmpty,
              reason: 'a revoked attempt is not replayed',
            );
            route.deliver(link);
            await tester.pumpAndSettle();
            expect(route.cubits.single.isSpMode, !sp);
            if (sp) {
              verifyNever(silent.refresh);
            } else {
              verify(silent.refresh).called(1);
            }
            route.close();
          },
        );
      }

      testWidgets(
        'the normal SP wallet refresh and a pending local reread do not abandon a valid SP link',
        (tester) async {
          final observed = StreamController<SilentSendLinkChange>.broadcast(
            sync: true,
          );
          addTearDown(() => unawaited(observed.close()));
          when(() => silent.sendLinkConfigurationChanges)
              .thenAnswer((_) => observed.stream);
          var reads = 0;
          when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
              .thenAnswer((_) async {
                reads++;
                return reads == 2
                    ? const Err(SilentSessionBusy('config reread pending'))
                    : const Ok(available);
              });
          final refresh = Completer<Result<SilentWallet?, SilentFailure>>();
          when(silent.refresh).thenAnswer((_) {
            observed.add(SilentSendLinkChange.configuration);
            return refresh.future;
          });
          final route = await mountLinkRoute(tester, host, silent: silent);
          route.deliver(link);
          await tester.pumpAndSettle();
          final cubit = route.cubits.single;
          expect(cubit.state.paymentRequest, isNull);
          observed.add(SilentSendLinkChange.configuration);
          refresh.complete(
            Ok(
              SilentWallet(
                spAddress: '',
                network: BitcoinNetwork.testnet,
                balance: SilentBalance(
                  confirmedSat: Sats.fromInt(100000),
                  totalUnifiedSat: Sats.fromInt(100000),
                ),
                isScanning: false,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(reads, 2);
          expect(cubit.state.paymentRequest, isNull);
          observed.add(SilentSendLinkChange.configuration);
          await tester.pumpAndSettle();
          expect(cubit.state.paymentRequestAddress, address);
          expect(cubit.state.inputAmountSat, 12345);
          expect(route.cubits, hasLength(1));
          verify(silent.refresh).called(1);
          route.close();
        },
      );

      for (final sp in [true, false]) {
        testWidgets(
          '${sp ? 'SP' : 'Bitcoin fallback'} keeps exact sats after explicit Continue',
          (tester) async {
            final wallet = _bitcoinWallet(
              network: BitcoinNetwork.testnet,
              balanceSat: 1000000,
              signer: WalletSigner.remote,
            );
            stubSweepLoad(
              wallet: wallet,
              utxos: [
                walletUtxoFixture(
                  walletId: wallet.id,
                  txId: 'funding',
                  sats: 100000,
                ),
              ],
            );
            when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
                .thenAnswer((_) async => Ok(sp ? available : absent));
            final amount = Sats.fromInt(12345);
            when(
              () => silent.validateRecipient(
                input: address,
                amountSat: amount,
                isMax: false,
              ),
            ).thenAnswer(
              (_) async => Ok(
                SilentRecipientSp(
                  address: SilentAddress(address),
                  amountSat: amount,
                  isMax: false,
                ),
              ),
            );
            when(
              () => bestWalletUsecase.execute(
                wallets: [wallet],
                request: any(named: 'request'),
                amountSat: 12345,
              ),
            ).thenReturn(Ok(wallet));
            when(
              () => prepareBitcoinSendUsecase.execute(
                walletId: wallet.id,
                recipients: any(named: 'recipients'),
                networkFee: any(named: 'networkFee'),
                replaceByFee: any(named: 'replaceByFee'),
                selectedInputs: any(named: 'selectedInputs'),
                selectedOnly: false,
                hasFrozenInputs: false,
              ),
            ).thenAnswer(
              (_) async => Ok((
                unsignedPsbt: 'unsigned',
                txSize: 110,
                isToSelf: false,
                recipientAmountsSat: [amount],
              )),
            );
            when(
              () =>
                  calculateBitcoinAbsoluteFeesUsecase.execute(psbt: 'unsigned'),
            ).thenAnswer((_) async => 1000);
            final route = await mountLinkRoute(tester, host, silent: silent);
            route.deliver(link);
            await tester.pumpAndSettle();
            final cubit = route.cubits.single;
            expect(cubit.state.step, SendStep.address);
            expectNoPaymentActivity();
            verifyNever(
              () => silent.validateRecipient(
                input: any(named: 'input'),
                amountSat: any(named: 'amountSat'),
                isMax: any(named: 'isMax'),
              ),
            );
            await cubit.continueOnAddressConfirmed();
            expect(cubit.state.inputAmountSat, 12345);
            expect(cubit.state.paymentRequest?.amountSat, 12345);
            if (sp) {
              expect(cubit.state.step, SendStep.amount);
              verify(
                () => silent.validateRecipient(
                  input: address,
                  amountSat: amount,
                  isMax: false,
                ),
              ).called(1);
              verifyZeroInteractions(prepareBitcoinSendUsecase);
            } else {
              expect(cubit.state.step, SendStep.confirm);
              final prepared =
                  verify(
                        () => prepareBitcoinSendUsecase.execute(
                          walletId: wallet.id,
                          recipients: captureAny(named: 'recipients'),
                          networkFee: any(named: 'networkFee'),
                          replaceByFee: any(named: 'replaceByFee'),
                          selectedInputs: any(named: 'selectedInputs'),
                          selectedOnly: false,
                          hasFrozenInputs: false,
                        ),
                      ).captured.single
                      as List<BitcoinTransactionRecipient>;
              expect(prepared.single.address, recipient);
              expect(prepared.single.amountSat, amount);
            }
            verifyZeroInteractions(signBitcoinTxUsecase);
            verifyZeroInteractions(broadcastBitcoinTxUsecase);
            route.close();
          },
        );
      }

      for (final revoke in [true, false]) {
        testWidgets(
          'suspended Send entry ${revoke ? 'revoked by a modal' : 'remains admitted'}',
          (tester) async {
            final gate = Completer<void>();
            var requested = false;
            when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
                .thenAnswer((_) async => const Ok(available));
            final route = await mountLinkRoute(
              tester,
              host,
              silent: silent,
              onEnter: (_, _, next, _) async {
                if (next.uri.path == '/send' && !requested) {
                  requested = true;
                  await gate.future;
                }
                return const Allow();
              },
            );
            route.deliver(link);
            await tester.pumpAndSettle();
            expect(requested, isTrue);
            expect(route.cubits, isEmpty);
            verifyNever(silent.refresh);
            if (revoke) {
              final context = tester.element(find.text('Wallet'));
              unawaited(
                showDialog<void>(
                  context: context,
                  builder: (_) => const Dialog(child: Text('Covered')),
                ),
              );
              await tester.pumpAndSettle();
              Navigator.of(context).pop();
              await tester.pumpAndSettle();
            }
            gate.complete();
            await tester.pumpAndSettle();
            expect(route.cubits, hasLength(revoke ? 0 : 1));
            if (revoke) {
              verifyNever(silent.refresh);
              expect(find.text('Wallet'), findsOneWidget);
              route.deliver(link);
              await tester.pumpAndSettle();
              expect(route.cubits, hasLength(1));
            }
            verify(silent.refresh).called(1);
            route.close();
          },
        );
      }

      for (final manual in [false, true]) {
        testWidgets(
          'editing a fallback recipient ${manual ? 'preserves a manual note' : 'drops the imported note'}',
          (tester) async {
            final wallet = _bitcoinWallet(
              network: BitcoinNetwork.testnet,
              balanceSat: 1000000,
            );
            stubSweepLoad(wallet: wallet, utxos: const []);
            final walletRefreshes =
                StreamController<Result<SendSource?, SendFailure>>.broadcast();
            addTearDown(() => unawaited(walletRefreshes.close()));
            when(() => loadSources.watchFinished(wallet.key))
                .thenAnswer((_) => walletRefreshes.stream);
            when(
              () => bestWalletUsecase.execute(
                wallets: [wallet],
                request: any(named: 'request'),
                amountSat: any(named: 'amountSat'),
              ),
            ).thenReturn(Ok(wallet));
            when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
                .thenAnswer((_) async => const Ok(absent));
            const bob = 'tb1qnewrecipient';
            when(() => detectBitcoinStringUsecase.execute(data: bob))
                .thenAnswer(
                  (_) async => const PaymentRequest.bip21(
                    network: BitcoinNetwork.testnet,
                    uri: '',
                    address: bob,
                    label: 'Bob',
                  ),
                );
            final route = await mountLinkRoute(tester, host, silent: silent);
            route.deliver('bitcoin:$recipient?sp=$address&label=Alice');
            await tester.pumpAndSettle();
            final cubit = route.cubits.single;
            await cubit.continueOnAddressConfirmed();
            expect(cubit.state.step, SendStep.amount);
            expect(cubit.state.label, 'Alice');
            if (manual) cubit.noteChanged('My note');
            cubit.backClicked();
            await cubit.onChangedText('');
            expect(cubit.state.label, manual ? 'My note' : isEmpty);
            await cubit.onChangedText(bob);
            await tester.runAsync(
              () => cubit.continueOnAddressConfirmed().timeout(
                const Duration(seconds: 4),
              ),
            );
            expect(cubit.state.step, SendStep.amount);
            expect(cubit.state.label, manual ? 'My note' : 'Bob');
            verifyZeroInteractions(prepareBitcoinSendUsecase);
            route.close();
          },
        );
      }

      for (final sp in [true, false]) {
        for (final scale in [1.0, 2.0]) {
          testWidgets(
            '${sp ? 'SP' : 'fallback'} publishes a complete neutral summary at $scale',
            (tester) async {
              tester.view.devicePixelRatio = 1;
              tester.view.physicalSize = const Size(390, 844);
              addTearDown(tester.view.resetDevicePixelRatio);
              addTearDown(tester.view.resetPhysicalSize);
              final initial =
                  Completer<
                    Result<SilentSendLinkAvailability, SilentFailure>
                  >();
              var choosing = true;
              when(
                () => silent.canReceiveSendLink(BitcoinNetwork.testnet),
              ).thenAnswer((_) {
                if (!choosing) return Future.value(Ok(sp ? available : absent));
                choosing = false;
                return initial.future;
              });
              final route = await mountLinkRoute(
                tester,
                host,
                silent: silent,
                scaler: TextScaler.linear(scale),
              );
              route.deliver(link);
              await tester.pumpAndSettle();
              expect(route.cubits, isEmpty);
              verifyNever(silent.refresh);
              initial.complete(Ok(sp ? available : absent));
              await tester.pumpAndSettle();
              final cubit = route.cubits.single;
              final destination = sp ? address : recipient;
              final summary =
                  '${sp ? 'Silent payment address' : 'Bitcoin address'} · 12,345 sats';
              expect(cubit.state.step, SendStep.address);
              expect(cubit.state.copiedRawPaymentRequest, destination);
              expect(cubit.state.paymentRequest?.amountSat, 12345);
              expect(cubit.state.inputAmountSat, 12345);
              expect(cubit.state.label, isEmpty);
              expect(find.text(summary), findsOneWidget);
              final semantics = tester.ensureSemantics();
              try {
                await tester.pump();
                expect(
                  find.bySemanticsLabel(RegExp(RegExp.escape(summary))),
                  findsOneWidget,
                );
                expect(find.bySemanticsLabel('Continue'), findsOneWidget);
              } finally {
                semantics.dispose();
              }
              expect(tester.getRect(find.text(summary)).bottom, lessThan(844));
              final field = tester.widget<BullPaymentDestinationInput>(
                find.byType(BullPaymentDestinationInput),
              );
              expect(field.kind, scale == 1 ? summary : isNull);
              expect(
                find.byType(BullSettingsEntryTile),
                sp ? findsNothing : findsOneWidget,
              );
              final continueButton = find.widgetWithText(
                BullButton,
                'Continue',
              );
              expect(
                tester.widget<BullButton>(continueButton).disabled,
                isFalse,
              );
              expect(
                tester.getSize(continueButton).height,
                greaterThanOrEqualTo(48),
              );
              expectNoPaymentActivity();
              verifyZeroInteractions(detectBitcoinStringUsecase);
              verifyZeroInteractions(previewBitcoinFeeUsecase);
              verifyZeroInteractions(previewBitcoinFeePresetsUsecase);
              verifyNever(
                () => silent.validateRecipient(
                  input: any(named: 'input'),
                  amountSat: any(named: 'amountSat'),
                  isMax: any(named: 'isMax'),
                ),
              );
              verifyNever(
                () => silent.preparePayment(
                  recipients: any(named: 'recipients'),
                  feerateSatVb: any(named: 'feerateSatVb'),
                ),
              );
              if (sp) {
                verify(silent.refresh).called(1);
              } else {
                verifyNever(silent.refresh);
              }
              route.close();
            },
          );
        }
      }

      testWidgets('local recheck cannot overwrite a draft still being typed', (
        tester,
      ) async {
        final recheck =
            Completer<Result<SilentSendLinkAvailability, SilentFailure>>();
        var choosing = true;
        when(() => silent.canReceiveSendLink(BitcoinNetwork.testnet))
            .thenAnswer((_) {
              if (!choosing) return recheck.future;
              choosing = false;
              return Future.value(const Ok(absent));
            });
        when(
          () => detectBitcoinStringUsecase.execute(data: recipient),
        ).thenAnswer(
          (_) async =>
              const PaymentRequest.bitcoin(address: recipient, isTestnet: true),
        );
        final route = await mountLinkRoute(tester, host, silent: silent);
        route.deliver(link);
        await tester.pumpAndSettle();
        final cubit = route.cubits.single;
        expect(cubit.state.paymentRequest, isNull);
        await tester.enterText(find.byType(TextField), recipient);
        recheck.complete(const Ok(absent));
        await tester.pumpAndSettle();
        expect(cubit.state.paymentRequest, isA<BitcoinPaymentRequest>());
        expect(cubit.state.inputAmountSat, 0);
        expectNoPaymentActivity();
        route.close();
      });
    });

    for (final lock in [true, false]) {
      testWidgets(
        'does not publish a link after ${lock ? 'locking' : 'changing network'} during detection',
        (tester) async {
          final detection = Completer<PaymentRequest>();
          when(() => detectBitcoinStringUsecase.execute(data: raw))
              .thenAnswer((_) => detection.future);
          var unlocked = true;
          var network = NetworkEnv.testnet;
          final route = await mountLinkRoute(
            tester,
            (router) => (
              network: network,
              foreground: true,
              unlocked: unlocked,
              navigationReady: true,
              homeVisible: !router.canPop(),
              waitingForUnlock: !unlocked,
            ),
          );
          route.deliver();
          await tester.pumpAndSettle();
          final cubit = route.cubits.single;
          verify(() => detectBitcoinStringUsecase.execute(data: raw)).called(1);
          expect(cubit.state.copiedRawPaymentRequest, isEmpty);
          final emitted = <SendState>[];
          final subscription = cubit.stream.listen(emitted.add);
          addTearDown(subscription.cancel);
          if (lock) {
            unlocked = false;
          } else {
            network = NetworkEnv.mainnet;
          }
          route.invalidate(locked: lock);
          // Returning to the same host facts cannot restore a revoked claim.
          unlocked = true;
          network = NetworkEnv.testnet;
          detection.complete(request);
          await tester.pumpAndSettle();
          expect(cubit.isClosed, isFalse);
          expect(
            emitted.map((state) => state.copiedRawPaymentRequest),
            everyElement(isEmpty),
          );
          expect(cubit.state.paymentRequest, isNull);
          expectNoPaymentActivity();
          route.close();
        },
      );
    }

    testWidgets('deduplicates immediately after a slow Send prefill and Back', (
      tester,
    ) async {
      final wallets = Completer<Result<List<SendSource>, SendFailure>>();
      when(() => loadSources.execute()).thenAnswer((_) => wallets.future);
      final route = await mountLinkRoute(
        tester,
        (router) => (
          network: NetworkEnv.testnet,
          foreground: true,
          unlocked: true,
          navigationReady: true,
          homeVisible: !router.canPop(),
          waitingForUnlock: false,
        ),
      );
      route.deliver();
      await tester.pumpAndSettle();
      final cubit = route.cubits.single;
      expect(cubit.state.paymentRequest, isNull);
      await tester.pump(const Duration(seconds: 3));
      wallets.complete(Ok([_bitcoinLocalWallet()]));
      await tester.pumpAndSettle();
      expect(cubit.state.paymentRequest, request);
      route.router.pop();
      await tester.pumpAndSettle();
      route.deliver();
      await tester.pumpAndSettle();
      expect(route.cubits, hasLength(1));
      await tester.pump(const Duration(seconds: 2));
      route.deliver();
      await tester.pumpAndSettle();
      expect(route.cubits, hasLength(2));
      route.close();
    });

    for (final exit in ['detector failure', 'manual winner', 'cubit close']) {
      testWidgets(
        'an abandoned link after $exit allows a different link after Home go',
        (tester) async {
          const next = 'bitcoin:$recipient?amount=0.002';
          const nextRequest = PaymentRequest.bip21(
            uri: next,
            address: recipient,
            network: BitcoinNetwork.testnet,
            amountSat: 200000,
          );
          const manualRequest = PaymentRequest.bitcoin(
            address: recipient,
            isTestnet: true,
          );
          final detection = Completer<PaymentRequest>();
          final nextDetection = Completer<PaymentRequest>();
          when(() => detectBitcoinStringUsecase.execute(data: raw))
              .thenAnswer((_) => detection.future);
          when(() => detectBitcoinStringUsecase.execute(data: next))
              .thenAnswer((_) => nextDetection.future);
          when(() => detectBitcoinStringUsecase.execute(data: recipient))
              .thenAnswer((_) async => manualRequest);
          final route = await mountLinkRoute(
            tester,
            (router) => (
              network: NetworkEnv.testnet,
              foreground: true,
              unlocked: true,
              navigationReady: true,
              homeVisible: !router.canPop(),
              waitingForUnlock: false,
            ),
          );
          route.deliver();
          await tester.pumpAndSettle();
          final first = route.cubits.single;
          verify(() => detectBitcoinStringUsecase.execute(data: raw)).called(1);

          if (exit == 'detector failure') {
            detection.completeError(
              const FormatException('Invalid destination'),
            );
            await tester.pumpAndSettle();
            expect(first.state.copiedRawPaymentRequest, isEmpty);
          } else if (exit == 'manual winner') {
            await first.onChangedText(recipient);
            detection.complete(request);
            await tester.pumpAndSettle();
            expect(first.state.paymentRequest, manualRequest);
            expect(first.state.copiedRawPaymentRequest, recipient);
          }

          route.router.go('/');
          await tester.pumpAndSettle();
          expect(first.isClosed, isTrue);
          route.deliver(next);
          await tester.pumpAndSettle();
          expect(route.cubits, hasLength(2));
          verify(() => detectBitcoinStringUsecase.execute(data: next))
              .called(1);
          if (exit == 'cubit close') {
            // The old detector finishes while the second link owns its claim.
            detection.complete(request);
            await tester.pumpAndSettle();
            expect(first.state.copiedRawPaymentRequest, isEmpty);
          }
          nextDetection.complete(nextRequest);
          await tester.pumpAndSettle();
          expect(route.cubits.last.state.paymentRequest, nextRequest);
          expectNoPaymentActivity();
          route.close();
        },
      );
    }

    for (final phase in [
      'inventory waiting',
      'inventory failure',
      'manual edit',
      'settings waiting',
    ]) {
      testWidgets(
        'a reservation before take after $phase does not block the next link',
        (tester) async {
          const next = 'bitcoin:$recipient?amount=0.002';
          const nextRequest = PaymentRequest.bip21(
            uri: next,
            address: recipient,
            network: BitcoinNetwork.testnet,
            amountSat: 200000,
          );
          const manualRequest = PaymentRequest.bitcoin(
            address: recipient,
            isTestnet: true,
          );
          const settings = SettingsEntity(
            environment: Environment.testnet,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'USD',
          );
          final inventory = Completer<Result<List<SendSource>, SendFailure>>();
          final preferences =
              Completer<Result<SettingsEntity, PreferencesFailure>>();
          final nextDetection = Completer<PaymentRequest>();
          final sources = Ok<List<SendSource>, SendFailure>([
            _bitcoinLocalWallet(),
          ]);
          var inventoryReads = 0;
          var preferenceReads = 0;
          when(() => loadSources.execute()).thenAnswer(
            (_) => ++inventoryReads == 1 && phase != 'settings waiting'
                ? inventory.future
                : Future.value(sources),
          );
          when(() => getSettingsUsecase.fetch()).thenAnswer(
            (_) => ++preferenceReads == 1 && phase == 'settings waiting'
                ? preferences.future
                : Future.value(const Ok(settings)),
          );
          when(() => detectBitcoinStringUsecase.execute(data: next))
              .thenAnswer((_) => nextDetection.future);
          when(() => detectBitcoinStringUsecase.execute(data: recipient))
              .thenAnswer((_) async => manualRequest);
          final route = await mountLinkRoute(
            tester,
            (router) => (
              network: NetworkEnv.testnet,
              foreground: true,
              unlocked: true,
              navigationReady: true,
              homeVisible: !router.canPop(),
              waitingForUnlock: false,
            ),
          );
          route.deliver();
          await tester.pumpAndSettle();
          final first = route.cubits.single;
          expect(inventoryReads, 1);
          expect(preferenceReads, phase == 'settings waiting' ? 1 : 0);

          if (phase == 'inventory failure') {
            inventory.complete(
              const Err(SendUnexpectedFailure('Inventory fixture failed')),
            );
            await tester.pumpAndSettle();
            expect(first.state.failure, isA<SendUnexpectedFailure>());
          } else if (phase == 'manual edit') {
            await first.onChangedText(recipient);
            inventory.complete(sources);
            await tester.pumpAndSettle();
            expect(first.state.copiedRawPaymentRequest, recipient);
            expect(first.state.paymentRequest, manualRequest);
          }
          verifyNever(() => detectBitcoinStringUsecase.execute(data: raw));

          route.router.go('/');
          await tester.pumpAndSettle();
          expect(first.isClosed, isTrue);
          route.deliver(next);
          await tester.pumpAndSettle();
          expect(route.cubits, hasLength(2));
          verify(() => detectBitcoinStringUsecase.execute(data: next))
              .called(1);

          if (phase == 'inventory waiting') inventory.complete(sources);
          if (phase == 'settings waiting') {
            preferences.complete(const Ok(settings));
          }
          await tester.pumpAndSettle();
          verifyNever(() => detectBitcoinStringUsecase.execute(data: raw));
          nextDetection.complete(nextRequest);
          await tester.pumpAndSettle();
          expect(route.cubits.last.state.paymentRequest, nextRequest);
          expectNoPaymentActivity();
          route.close();
        },
      );
    }
  });

  for (final builtSats in [25000, 25001]) {
    test(
      'matches a single Bitcoin fiat quote to the confirmed $builtSats-sat output',
      () async {
        final wallet = _bitcoinLocalWallet();
        stubSweepLoad(wallet: wallet, utxos: const []);
        const address = 'bc1qfixture';
        when(
          () => detectBitcoinStringUsecase.execute(data: address),
        ).thenAnswer(
          (_) async =>
              const PaymentRequest.bitcoin(address: address, isTestnet: false),
        );
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: any(named: 'replaceByFee'),
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: false,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenAnswer(
          (_) async => Ok((
            unsignedPsbt: 'unsigned',
            txSize: 140,
            isToSelf: false,
            recipientAmountsSat: [Sats.fromInt(builtSats)],
          )),
        );
        when(
          () => signBitcoinTxUsecase.execute(
            psbt: 'unsigned',
            walletId: wallet.id,
          ),
        ).thenAnswer((_) async => (signedPsbt: 'signed', txSize: 140));
        when(
          () => calculateBitcoinAbsoluteFeesUsecase.execute(
            psbt: any(named: 'psbt'),
          ),
        ).thenAnswer((_) async => 140);

        final cubit = buildCubit(wallet: wallet);
        addTearDown(cubit.close);
        await cubit.loadWalletWithRatesAndFees();
        await cubit.onChangedText(address);
        await cubit.continueOnAddressConfirmed();
        expect(cubit.state.step, SendStep.amount);
        expect(cubit.state.usesRecipientList, isTrue);
        expect(cubit.state.recipientDrafts, hasLength(1));

        final quotedAt = DateTime.utc(2026, 11, 20, 12, 34);
        cubit.amountEntryChanged(
          sats: BigInt.from(25000),
          currencyCode: 'USD',
          text: '12.50',
          rate: 50000,
          quotedAt: quotedAt,
          isValid: true,
          isEdit: true,
        );
        await pumpEventQueue();
        final conversion = cubit.state.amountConversion;
        expect(conversion?.enteredText, '12.50');
        expect(conversion?.quotedAt, quotedAt);

        await cubit.onAmountConfirmed();
        expect(cubit.state.failure, isNull);
        expect(cubit.state.step, SendStep.confirm);
        expect(cubit.state.confirmedAmountSat, builtSats);
        expect(cubit.state.recipientAmountsSat, [builtSats]);
        expect(
          cubit.state.confirmedConversion,
          builtSats == 25000 ? conversion : null,
        );
      },
    );
  }

  test(
    'resuming an unfunded Lightning order reviews its pinned payin',
    () async {
      final wallet = _liquidWallet(balanceSat: 1000000);
      final quote = _MockOrderSwapQuote();
      final record = _MockOrderSwapRecord();
      final order = _MockOrderSwap();
      const invoice = PaymentRequest.bolt11(
        invoice: 'lnbc1-resumed',
        amountSat: 50000,
        paymentHash: 'hash',
        expiresAt: 2000000000,
        isTestnet: false,
      );
      when(() => quote.inAmountSat).thenReturn(BigInt.from(50500));
      when(() => record.localId).thenReturn('resumed-lightning-order');
      when(() => record.localPayinTransactionId).thenReturn(null);
      when(() => record.localStatus)
          .thenReturn(OrderSwapLocalStatus.awaitingUserConfirmation);
      when(() => record.order).thenReturn(order);
      when(() => order.payinAddress).thenReturn('lq1pinnedpayin');
      when(() => order.payinAmountSat).thenReturn(BigInt.from(51000));
      when(() => order.payoutAmountSat).thenReturn(BigInt.from(50000));
      when(
        () => getSendSwapQuoteUsecase.execute(
          wallet: wallet,
          amountSat: BigInt.from(50000),
        ),
      ).thenAnswer((_) async => Ok(quote));
      when(
        () => createSendSwapUsecase.execute(
          walletId: wallet.id,
          invoice: invoice as Bolt11PaymentRequest,
          amountSat: 50000,
          quote: quote,
          note: '',
        ),
      ).thenAnswer((_) async => Ok(record));
      when(() => watchSendSwapUsecase.execute('resumed-lightning-order'))
          .thenAnswer((_) => const Stream.empty());
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok([]));
      when(() => consolidation.isRequired(wallet.id))
          .thenAnswer((_) async => const Ok(false));
      when(
        () => prepareLiquidSendUsecase.execute(
          walletId: wallet.id,
          address: 'lq1pinnedpayin',
          feeRate: any(named: 'feeRate'),
          amountSat: 51000,
          drain: false,
          selectedInputs: null,
          hasFrozenInputs: false,
        ),
      ).thenAnswer((_) async => const Ok('reviewed-payin'));
      when(
        () => verifyExchangePayinUsecase.execute(
          psbtOrPset: 'reviewed-payin',
          record: record,
          walletId: wallet.id,
        ),
      ).thenAnswer((_) async => const Ok(null));
      when(
        () =>
            calculateLiquidAbsoluteFeesUsecase.execute(pset: 'reviewed-payin'),
      ).thenAnswer((_) async => 100);
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          step: SendStep.amount,
          sendType: SendType.lightning,
          selectedWallet: SendWalletBitcoin(wallet),
          paymentRequest: invoice,
          amount: '50000',
          inputAmountCurrencyCode: BitcoinUnit.sats.code,
          liquidFeesList: _sweepFeeOptions,
          unsignedPsbt: 'obsolete-payin',
          signedLiquidTx: 'obsolete-signature',
        ),
      );

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isNull);
      expect(cubit.state.lightningOrder, same(record));
      expect(cubit.state.step, SendStep.confirm);
      expect(cubit.state.confirmedAmountSat, 50000);
      expect(cubit.state.unsignedPsbt, 'reviewed-payin');
      expect(cubit.state.signedLiquidTx, isNull);
      verify(() => watchSendSwapUsecase.execute('resumed-lightning-order'))
          .called(1);
      verifyZeroInteractions(broadcastLiquidTxUsecase);
    },
  );

  test('Liquid-funded Bitcoin confirmation preserves payout amount', () async {
    final wallet = _liquidWallet(balanceSat: 1000000);
    final quote = _MockOrderSwapQuote();
    final record = _MockOrderSwapRecord();
    final order = _MockOrderSwap();
    when(() => quote.inAmountSat).thenReturn(BigInt.from(51000));
    when(() => record.localId).thenReturn('cross-chain-swap');
    when(() => record.order).thenReturn(order);
    when(() => order.payinAddress).thenReturn('lq1exchange');
    when(() => order.payinAmountSat).thenReturn(BigInt.from(51000));
    when(() => order.payoutAmountSat).thenReturn(BigInt.from(50000));
    when(
      () => getSendCrossChainQuoteUsecase.execute(
        wallet: wallet,
        amountSat: BigInt.from(50000),
        isInAmountFixed: false,
      ),
    ).thenAnswer((_) async => Ok(quote));
    when(
      () => createSendCrossChainSwapUsecase.execute(
        walletId: wallet.id,
        destinationAddress: 'bc1qrecipient',
        destinationIsTestnet: false,
        amountSat: 50000,
        isInAmountFixed: false,
        quotedCounterpartAmountSat: BigInt.from(51000),
      ),
    ).thenAnswer((_) async => Ok(record));
    when(() => watchSendSwapUsecase.execute('cross-chain-swap'))
        .thenAnswer((_) => const Stream.empty());
    when(() => coins.load(walletId: wallet.id)).thenAnswer((_) async => Ok([]));
    when(() => consolidation.isRequired(wallet.id))
        .thenAnswer((_) async => const Ok(false));
    when(
      () => prepareLiquidSendUsecase.execute(
        walletId: wallet.id,
        address: 'lq1exchange',
        feeRate: any(named: 'feeRate'),
        amountSat: 51000,
        drain: false,
        selectedInputs: null,
        hasFrozenInputs: false,
      ),
    ).thenAnswer((_) async => const Ok('swap-pset'));
    when(
      () => verifyExchangePayinUsecase.execute(
        psbtOrPset: 'swap-pset',
        record: record,
        walletId: wallet.id,
      ),
    ).thenAnswer((_) async => const Ok<void, SendFailure>(null));
    when(() => calculateLiquidAbsoluteFeesUsecase.execute(pset: 'swap-pset'))
        .thenAnswer((_) async => 100);
    final cubit = buildCubit();
    addTearDown(cubit.close);
    cubit.setStateForTest(
      SendState(
        step: SendStep.amount,
        sendType: SendType.bitcoin,
        selectedWallet: SendWalletBitcoin(wallet),
        paymentRequest: const PaymentRequest.bitcoin(
          address: 'bc1qrecipient',
          isTestnet: false,
        ),
        amount: '50000',
        bitcoinUnit: BitcoinUnit.sats,
        inputAmountCurrencyCode: BitcoinUnit.sats.code,
        bitcoinFeesList: _sweepFeeOptions,
        liquidFeesList: _sweepFeeOptions,
        recipientDrafts: const [
          (
            id: 0,
            address: 'bc1qrecipient',
            amount: '50000',
            receivesRemainder: false,
            isValid: true,
          ),
        ],
      ),
    );

    await cubit.onAmountConfirmed();

    expect(cubit.state.failure, isNull);
    expect(cubit.state.unsignedPsbt, 'swap-pset');
    expect(cubit.state.step, SendStep.confirm);
    expect(cubit.state.confirmedAmountSat, 50000);

    expect(await cubit.createTransaction(), isTrue);
    expect(cubit.state.confirmedAmountSat, 50000);
  });

  test('back and recipient edit cancel pending sweep confirmation', () async {
    final wallet = _bitcoinLocalWallet();
    final selected = walletUtxoFixture(
      walletId: wallet.id,
      txId: 'selected',
      sats: 75000,
    );
    stubSweepLoad(wallet: wallet, utxos: [selected]);

    final preparedAddresses = <String>[];
    final broadcastPayloads = <String>[];
    when(
      () => prepareBitcoinSendUsecase.execute(
        walletId: wallet.id,
        recipients: any(named: 'recipients'),
        networkFee: any(named: 'networkFee'),
        replaceByFee: true,
        selectedInputs: any(named: 'selectedInputs'),
        selectedOnly: true,
        hasFrozenInputs: any(named: 'hasFrozenInputs'),
      ),
    ).thenAnswer((invocation) async {
      final recipients =
          invocation.namedArguments[#recipients]
              as List<BitcoinTransactionRecipient>;
      final address = recipients.single.address;
      preparedAddresses.add(address);
      return Ok((
        unsignedPsbt: 'unsigned-$address',
        txSize: 110,
        isToSelf: false,
        recipientAmountsSat: [Sats.fromInt(74000)],
      ));
    });
    when(
      () => signBitcoinTxUsecase.execute(
        psbt: any(named: 'psbt'),
        walletId: wallet.id,
      ),
    ).thenAnswer(
      (invocation) async => (
        signedPsbt: 'signed-${invocation.namedArguments[#psbt]}',
        txSize: 110,
      ),
    );
    when(
      () =>
          calculateBitcoinAbsoluteFeesUsecase.execute(psbt: any(named: 'psbt')),
    ).thenAnswer((_) async => 1000);
    when(
      () => broadcastBitcoinTxUsecase.execute(
        any(),
        isPsbt: any(named: 'isPsbt'),
        network: BitcoinNetwork.mainnet,
      ),
    ).thenAnswer((invocation) async {
      broadcastPayloads.add(invocation.positionalArguments.single as String);
      return 'broadcast-txid';
    });
    when(
      () => watchWalletTransactionByTxIdUsecase.watchWalletTransactionByTxId(
        walletId: wallet.id,
        txId: any(named: 'txId'),
      ),
    ).thenAnswer((_) => const Stream.empty());
    when(() => detectBitcoinStringUsecase.execute(data: 'bc1qeditedrecipient'))
        .thenAnswer(
          (_) async => const PaymentRequest.bitcoin(
            address: 'bc1qeditedrecipient',
            isTestnet: false,
          ),
        );

    final cubit = buildCubit(
      wallet: wallet,
      initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
    );
    addTearDown(cubit.close);
    await cubit.loadWalletWithRatesAndFees();
    when(
      () => detectBitcoinStringUsecase.execute(data: 'bc1qapprovedrecipient'),
    ).thenAnswer(
      (_) async => const PaymentRequest.bitcoin(
        address: 'bc1qapprovedrecipient',
        isTestnet: false,
      ),
    );
    await cubit.scanAndContinue('bc1qapprovedrecipient');
    expect(cubit.state.failure, isNull);
    expect(cubit.state.step, SendStep.confirm);
    expect(
      cubit.state.signedBitcoinPsbt,
      'signed-unsigned-bc1qapprovedrecipient',
    );
    expect(preparedAddresses, ['bc1qapprovedrecipient']);

    // Only the first UTXO load after pressing final Confirm is held.
    // Any rebuild and the final validation get the same available coin.
    final refreshStarted = Completer<void>();
    final pendingRefresh = Completer<List<WalletUtxo>>();
    var holdNextLoad = true;
    when(() => coins.load(walletId: wallet.id)).thenAnswer(
      _coinAnswer((_) {
        if (holdNextLoad) {
          holdNextLoad = false;
          refreshStarted.complete();
          return pendingRefresh.future;
        }
        return Future.value([selected]);
      }),
    );

    final confirming = cubit.onConfirmTransactionClicked();
    await refreshStarted.future.timeout(const Duration(seconds: 3));
    cubit.backClicked();
    expect(cubit.state.step, SendStep.address);
    await cubit.onChangedText('bc1qeditedrecipient');
    expect(cubit.state.paymentRequestAddress, 'bc1qeditedrecipient');
    expect(cubit.state.signedBitcoinPsbt, isNull);
    // No Continue or Confirm is pressed for the newly pasted destination.
    pendingRefresh.complete([selected]);
    await confirming.timeout(const Duration(seconds: 3));

    expect(cubit.state.step, SendStep.address);
    expect(cubit.state.signedBitcoinPsbt, isNull);
    expect(
      broadcastPayloads,
      isEmpty,
      reason: 'Editing the recipient requires a new confirmation',
    );
  });

  test('a fee choice before the confirm step builds nothing', () async {
    final cubit = buildCubit();
    addTearDown(cubit.close);
    cubit.setStateForTest(
      SendState(
        step: SendStep.amount,
        sendType: SendType.lightning,
        selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
        paymentRequest: const PaymentRequest.lnAddress(address: 'a@b.com'),
        bitcoinFeesList: _sweepFeeOptions,
      ),
    );

    await cubit.feeOptionSelected(FeeSelection.slow);
    await cubit.replaceByFeeChanged(false);
    await cubit.customFeesChanged(const RelativeFee(500));

    // Only stored: no build, so no build failure under the amount field.
    expect(cubit.state.selectedFeeOption, FeeSelection.custom);
    expect(cubit.state.replaceByFee, isFalse);
    expect(cubit.state.failure, isNull);
    expect(cubit.state.unsignedPsbt, isNull);
  });

  group('SendCubit Liquid coin control', () {
    const outpoint = (txId: 'liquid-selected', vout: 0);
    const request = PaymentRequest.liquid(
      address: 'lq1recipient',
      isTestnet: false,
    );
    late SendSource wallet;
    late WalletUtxo selected;

    setUp(() {
      wallet = _liquidWallet(balanceSat: 300000);
      selected = WalletUtxo.liquid(
        walletId: wallet.id,
        txId: outpoint.txId,
        vout: outpoint.vout,
        scriptPubkey: '',
        amountSat: BigInt.from(75000),
        standardAddress: 'ex1own',
        confidentialAddress: 'lq1own',
      );
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      when(() => consolidation.isRequired(wallet.id))
          .thenAnswer((_) async => const Ok(false));
      when(
        () => prepareLiquidSendUsecase.execute(
          walletId: wallet.id,
          address: any(named: 'address'),
          feeRate: any(named: 'feeRate'),
          amountSat: any(named: 'amountSat'),
          drain: any(named: 'drain'),
          selectedInputs: {outpoint},
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer((_) async => const Ok('liquid-pset'));
      when(
        () => calculateLiquidAbsoluteFeesUsecase.execute(pset: 'liquid-pset'),
      ).thenAnswer((_) async => 100);
      when(
        () => signLiquidTxUsecase.execute(
          pset: 'liquid-pset',
          walletId: wallet.id,
        ),
      ).thenAnswer((_) async => 'signed-liquid-pset');
    });

    Future<_TestableSendCubit> start({bool sweep = false}) async {
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: sweep ? {outpoint} : {},
        initialSelectedOutpoints: sweep ? {} : {outpoint},
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();
      when(() => detectBitcoinStringUsecase.execute(data: 'lq1recipient'))
          .thenAnswer((_) async => request);
      await cubit.scanAndContinue('lq1recipient');
      return cubit;
    }

    test(
      'opens selected Send at amount entry and preserves the fixed output',
      () async {
        final cubit = await start();
        expect(cubit.state.step, SendStep.amount);
        expect(cubit.state.sendType, SendType.liquid);
        expect(cubit.state.maxAvailableBalanceSat, 75000);
        expect(cubit.state.canAddRecipient, isFalse);
        await cubit.amountChanged(amount: '20000');
        await cubit.onAmountConfirmed();
        expect(cubit.state.failure, isNull);
        expect(cubit.state.confirmedAmountSat, 20000);
        expect(cubit.state.unsignedPsbt, 'liquid-pset');
        verify(
          () => prepareLiquidSendUsecase.execute(
            walletId: wallet.id,
            address: 'lq1recipient',
            amountSat: 20000,
            feeRate: any(named: 'feeRate'),
            drain: false,
            selectedInputs: {outpoint},
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).called(1);
      },
    );

    test(
      'Liquid Max keeps sats canonical with a BTC display preference',
      () async {
        final cubit = await start();
        cubit.setStateForTest(
          cubit.state.copyWith(bitcoinUnit: BitcoinUnit.btc),
        );
        await cubit.amountChanged(isMax: true);
        expect(cubit.state.inputAmountCurrencyCode, 'sats');
        expect(cubit.state.inputAmountSat, 74900);
        expect(cubit.preparedMaxAmountSat, 74900);
      },
    );

    test(
      'sweeps selected balance minus the built fee and signs the PSET',
      () async {
        final cubit = await start(sweep: true);
        expect(cubit.state.failure, isNull);
        expect(cubit.state.step, SendStep.confirm);
        expect(cubit.state.confirmedAmountSat, 74900);
        expect(cubit.state.isPayjoinAvailable, isFalse);
        await cubit.signTransaction();
        expect(cubit.state.signedLiquidTx, 'signed-liquid-pset');
        verify(
          () => prepareLiquidSendUsecase.execute(
            walletId: wallet.id,
            address: 'lq1recipient',
            amountSat: any(named: 'amountSat'),
            feeRate: any(named: 'feeRate'),
            drain: true,
            selectedInputs: {outpoint},
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).called(1);
      },
    );

    test(
      'keeps selected inputs in the absolute-fee estimate and final build',
      () async {
        final cubit = await start(sweep: true);
        when(() => calculateLiquidPsetSizeUsecase.execute(pset: 'liquid-pset'))
            .thenAnswer((_) async => const Ok(1000));
        when(
          () => calculateLiquidAbsoluteFeesUsecase.execute(pset: 'liquid-pset'),
        ).thenAnswer((_) async => 200);
        cubit.setStateForTest(
          cubit.state.copyWith(
            selectedFeeOption: FeeSelection.custom,
            customFee: const AbsoluteFee(200),
          ),
        );

        await cubit.createTransaction();

        expect(cubit.state.failure, isNull);
        expect(cubit.state.confirmedAmountSat, 74800);
        expect(cubit.state.requiredInputOutpoints, {outpoint});
        verify(
          () => prepareLiquidSendUsecase.execute(
            walletId: wallet.id,
            address: 'lq1recipient',
            amountSat: any(named: 'amountSat'),
            feeRate: const RelativeFee(25),
            drain: true,
            selectedInputs: {outpoint},
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).called(1);
        verify(
          () => prepareLiquidSendUsecase.execute(
            walletId: wallet.id,
            address: 'lq1recipient',
            amountSat: any(named: 'amountSat'),
            feeRate: const RelativeFee(50),
            drain: true,
            selectedInputs: {outpoint},
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).called(1);
      },
    );

    test(
      'clears the previous fee when selected funds cannot cover a rebuild',
      () async {
        final cubit = await start(sweep: true);
        when(
          () => prepareLiquidSendUsecase.execute(
            walletId: wallet.id,
            address: any(named: 'address'),
            amountSat: any(named: 'amountSat'),
            feeRate: any(named: 'feeRate'),
            drain: true,
            selectedInputs: {outpoint},
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenAnswer(
          (_) async => const Err(SendSelectedCoinsInsufficientFailure()),
        );

        expect(await cubit.createTransaction(), isFalse);
        expect(
          cubit.state.failure,
          isA<SendSelectedCoinsInsufficientFailure>(),
        );
        expect(cubit.state.absoluteFees, isNull);
        expect(cubit.state.unsignedPsbt, isNull);
        expect(cubit.state.disableConfirmSend, isTrue);
      },
    );

    for (final failure in <SendFailure>[
      const SendConsolidationRequiredFailure(),
      const SendTransactionBuildFailure(),
    ]) {
      test(
        'stops signing and broadcast after ${failure.runtimeType}',
        () async {
          final cubit = await start(sweep: true);
          when(
            () => prepareLiquidSendUsecase.execute(
              walletId: wallet.id,
              address: any(named: 'address'),
              amountSat: any(named: 'amountSat'),
              feeRate: any(named: 'feeRate'),
              drain: true,
              selectedInputs: {outpoint},
              hasFrozenInputs: any(named: 'hasFrozenInputs'),
            ),
          ).thenAnswer((_) async => Err(failure));
          expect(await cubit.createTransaction(), isFalse);
          expect(
            cubit.state.consolidationRequired,
            failure is SendConsolidationRequiredFailure,
          );
          expect(cubit.state.buildingTransaction, isFalse);
          expect(cubit.state.unsignedPsbt, isNull);
          await cubit.signTransaction();
          await cubit.broadcastTransaction();
          verifyNever(
            () => signLiquidTxUsecase.execute(
              pset: any(named: 'pset'),
              walletId: any(named: 'walletId'),
            ),
          );
          verifyNever(
            () => broadcastLiquidTxUsecase.execute(
              any(),
              network: any(named: 'network'),
            ),
          );
        },
      );
    }

    test('ignores a Liquid build completing after Back', () async {
      final cubit = await start(sweep: true);
      final started = Completer<void>();
      final pending = Completer<Result<String, SendFailure>>();
      when(
        () => prepareLiquidSendUsecase.execute(
          walletId: wallet.id,
          address: any(named: 'address'),
          amountSat: any(named: 'amountSat'),
          feeRate: any(named: 'feeRate'),
          drain: true,
          selectedInputs: {outpoint},
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer((_) {
        started.complete();
        return pending.future;
      });
      final rebuilding = cubit.createTransaction();
      await started.future;
      cubit.backClicked();
      pending.complete(const Ok('stale-pset'));
      expect(await rebuilding, isFalse);
      expect(cubit.state.unsignedPsbt, isNull);
      expect(cubit.state.signedLiquidTx, isNull);
    });

    test('does not broadcast a signature after Liquid inputs change', () async {
      final second = selected.copyWith(txId: 'liquid-second', vout: 1);
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok([selected, second]));
      when(
        () => prepareLiquidSendUsecase.execute(
          walletId: wallet.id,
          address: any(named: 'address'),
          feeRate: any(named: 'feeRate'),
          amountSat: any(named: 'amountSat'),
          drain: any(named: 'drain'),
          selectedInputs: any(named: 'selectedInputs'),
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer((invocation) async {
        final inputs =
            invocation.namedArguments[#selectedInputs] as Set<Outpoint>?;
        final pset = inputs != null && inputs.length == 1
            ? inputs.contains(outpoint)
                  ? 'liquid-pset'
                  : 'liquid-pset-b'
            : 'liquid-pset-ab';
        return Ok(pset);
      });
      when(
        () => calculateLiquidAbsoluteFeesUsecase.execute(
          pset: any(named: 'pset'),
        ),
      ).thenAnswer((_) async => 100);
      final cubit = await start();
      await cubit.amountChanged(amount: '20000');
      await cubit.onAmountConfirmed();
      expect(cubit.state.unsignedPsbt, 'liquid-pset');

      final started = Completer<void>();
      final signed = Completer<String>();
      when(
        () => signLiquidTxUsecase.execute(
          pset: 'liquid-pset',
          walletId: wallet.id,
        ),
      ).thenAnswer((_) {
        started.complete();
        return signed.future;
      });
      when(
        () => broadcastLiquidTxUsecase.execute(
          any(),
          network: any(named: 'network'),
        ),
      ).thenThrow(Exception('broadcast reached'));

      final confirming = cubit.onConfirmTransactionClicked();
      await started.future;
      expect(cubit.state.step, SendStep.confirm);
      expect(cubit.state.signingTransaction, isTrue);
      await cubit.utxoSelected(second);
      expect(cubit.state.unsignedPsbt, 'liquid-pset-ab');
      await cubit.utxoSelected(selected);
      expect(cubit.state.requiredInputOutpoints, {second.outpoint});
      expect(cubit.state.unsignedPsbt, 'liquid-pset-b');
      signed.complete('signed-original-inputs');
      await confirming;
      expect(cubit.state.unsignedPsbt, 'liquid-pset-b');

      verifyNever(
        () => broadcastLiquidTxUsecase.execute(
          'signed-original-inputs',
          network: wallet.network,
        ),
      );
      expect(cubit.state.signedLiquidTx, isNull);
      expect(cubit.state.signingTransaction, isFalse);
    });

    for (final broadcastStarted in [false, true]) {
      test(
        broadcastStarted
            ? 'finishes a broadcast when wallet coins change in flight'
            : 'returns to confirmation when wallet coins change during validation',
        () async {
          final cubit = await start();
          await cubit.amountChanged(amount: '20000');
          await cubit.onAmountConfirmed();
          final pendingStarted = Completer<void>();
          final validation = Completer<List<WalletUtxo>>();
          final broadcast = Completer<String>();
          var available = [selected];
          when(() => coins.load(walletId: wallet.id)).thenAnswer(
            _coinAnswer((_) async {
              if (!broadcastStarted &&
                  cubit.state.step == SendStep.sending &&
                  !pendingStarted.isCompleted) {
                pendingStarted.complete();
                return validation.future;
              }
              return available;
            }),
          );
          when(
            () => broadcastLiquidTxUsecase.execute(
              'signed-liquid-pset',
              network: wallet.network,
            ),
          ).thenAnswer((_) {
            pendingStarted.complete();
            return broadcast.future;
          });

          final confirming = cubit.onConfirmTransactionClicked();
          await pendingStarted.future;
          available = [
            selected,
            WalletUtxo.liquid(
              walletId: wallet.id,
              txId: 'new-liquid-coin',
              vout: 0,
              scriptPubkey: '',
              amountSat: BigInt.from(10000),
              standardAddress: 'ex1own',
              confidentialAddress: 'lq1own',
            ),
          ];
          await cubit.loadUtxos();
          final stepAfterSync = cubit.state.step;
          validation.complete([selected]);
          broadcast.complete('broadcast-txid');
          await confirming;

          expect(
            stepAfterSync,
            broadcastStarted ? SendStep.sending : SendStep.confirm,
          );
          expect(
            cubit.state.step,
            broadcastStarted ? SendStep.success : SendStep.confirm,
          );
          expect(cubit.state.txId, broadcastStarted ? 'broadcast-txid' : null);
          expect(cubit.state.broadcastingTransaction, isFalse);
          expect(cubit.state.signedLiquidTx, isNull);
          if (broadcastStarted) {
            verify(
              () => broadcastLiquidTxUsecase.execute(
                'signed-liquid-pset',
                network: wallet.network,
              ),
            ).called(1);
          } else {
            verifyNever(
              () => broadcastLiquidTxUsecase.execute(
                any(),
                network: any(named: 'network'),
              ),
            );
          }
        },
      );
    }

    test('rejects a newly frozen Liquid coin before broadcasting', () async {
      final cubit = await start(sweep: true);
      await cubit.signTransaction();
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok([selected.copyWith(isFrozen: true)]));

      await cubit.broadcastTransaction();

      expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
      expect(cubit.state.signedLiquidTx, isNull);
      verifyNever(
        () => broadcastLiquidTxUsecase.execute(
          any(),
          network: any(named: 'network'),
        ),
      );
    });

    test(
      'rejects cross-chain destinations while Liquid coins are selected',
      () async {
        final cubit = await start();
        when(() => detectBitcoinStringUsecase.execute(data: 'bc1qrecipient'))
            .thenAnswer(
              (_) async => const PaymentRequest.bitcoin(
                address: 'bc1qrecipient',
                isTestnet: false,
              ),
            );
        await cubit.scanAndContinue('bc1qrecipient');
        expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
        expect(cubit.state.selectedBitcoinWallet, wallet);
        expect(await cubit.addRecipient(), isFalse);
      },
    );
  });

  group('SendCubit initial selected coins', () {
    for (final isSweep in [false, true]) {
      final flow = isSweep ? 'sweep' : 'send';

      test(
        'makes selected $flow usable before currency data finishes',
        () async {
          final wallet = _bitcoinLocalWallet();
          final selected = walletUtxoFixture(
            walletId: wallet.id,
            txId: 'selected',
            sats: 75000,
          );
          stubSweepLoad(wallet: wallet, utxos: [selected]);
          final currencies = Completer<Result<double, SendFailure>>();
          when(
            () => send.exchangeRate(currencyCode: any(named: 'currencyCode')),
          ).thenAnswer((_) => currencies.future);
          final cubit = buildCubit(
            wallet: wallet,
            initialSelectedOutpoints: isSweep
                ? const {}
                : const {(txId: 'selected', vout: 0)},
            initialSweepOutpoints: isSweep
                ? const {(txId: 'selected', vout: 0)}
                : const {},
          );
          addTearDown(cubit.close);
          final initialized = cubit.stream.firstWhere(
            (state) =>
                !state.loadingBestWallet && state.selectedUtxos.isNotEmpty,
          );
          var loadCompleted = false;

          final load = cubit.loadWalletWithRatesAndFees().then(
            (_) => loadCompleted = true,
          );
          await initialized;

          expect(cubit.state.selectedUtxos, [selected]);
          expect(cubit.state.loadingBestWallet, isFalse);
          expect(loadCompleted, isFalse);

          currencies.complete(const Ok(50000.0));
          await load;
        },
      );
    }

    test(
      'opens a normal Bitcoin send with the requested coins selected',
      () async {
        final wallet = _bitcoinLocalWallet();
        final otherWallet = _bitcoinWallet(balanceSat: 500000);
        final selected = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'selected',
          sats: 75000,
        );
        final other = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'other',
          sats: 225000,
        );
        stubSweepLoad(wallet: wallet, utxos: [selected, other]);
        final cubit = buildCubit(
          wallet: wallet,
          initialSelectedOutpoints: const {(txId: 'selected', vout: 0)},
        );
        addTearDown(cubit.close);

        await cubit.loadWalletWithRatesAndFees();

        expect(cubit.state.isSweep, isFalse);
        expect(cubit.state.sendType, SendType.bitcoin);
        expect(cubit.state.sendMax, isFalse);
        expect(cubit.state.amount, isEmpty);
        expect(cubit.state.selectedBitcoinWallet, wallet);
        expect(cubit.state.selectedUtxos, [selected]);
        expect(cubit.state.maxAvailableBalanceSat, 75000);
        expect(cubit.state.isPayjoinAvailable, isFalse);
        expect(cubit.state.failure, isNull);

        cubit.setStateForTest(
          cubit.state.copyWith(wallets: [wallet, otherWallet]),
        );
        await cubit.updateSelectedWallet(otherWallet);

        expect(cubit.state.selectedBitcoinWallet, wallet);
        expect(cubit.state.selectedUtxos, [selected]);
        expect(cubit.state.selectableWallets, [wallet]);
      },
    );

    test('keeps selected-input BIP21 sends on chain', () async {
      final wallet = _bitcoinLocalWallet();
      final liquidWallet = _liquidWallet(balanceSat: 1000000);
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      const request = PaymentRequest.bip21(
        network: BitcoinNetwork.mainnet,
        uri: 'bitcoin:bc1qfirst?lightning=lnbc1invoice',
        address: 'bc1qfirst',
        lightning: 'lnbc1invoice',
      );
      const invoice = PaymentRequest.bolt11(
        invoice: 'lnbc1invoice',
        amountSat: 0,
        paymentHash: 'hash',
        expiresAt: 2000000000,
        isTestnet: false,
      );
      var parsedLightning = false;
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      when(() => loadSources.execute())
          .thenAnswer((_) async => Ok([wallet, liquidWallet]));
      when(
        () => bestWalletUsecase.execute(
          wallets: [wallet, liquidWallet],
          request: invoice,
          amountSat: 0,
        ),
      ).thenReturn(Ok(liquidWallet));
      final cubit = buildCubit(
        wallet: wallet,
        initialSelectedOutpoints: const {(txId: 'selected', vout: 0)},
        parsePaymentRequest: (_) async {
          parsedLightning = true;
          return invoice;
        },
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();
      cubit.setStateForTest(cubit.state.copyWith(paymentRequest: request));

      await cubit.continueOnAddressConfirmed();

      expect(parsedLightning, isFalse);
      expect(cubit.state.paymentRequest, request);
      expect(cubit.state.sendType, SendType.bitcoin);
      expect(cubit.state.selectedBitcoinWallet, wallet);
      expect(cubit.state.selectedUtxos, [selected]);
      expect(cubit.state.selectedInputOutpoints, {(txId: 'selected', vout: 0)});
      expect(cubit.state.step, SendStep.amount);
    });

    test('keeps an unavailable launch selection in exact-input mode', () async {
      final wallet = _bitcoinLocalWallet();
      stubSweepLoad(wallet: wallet, utxos: const []);
      final cubit = buildCubit(
        wallet: wallet,
        initialSelectedOutpoints: const {(txId: 'missing', vout: 0)},
      );
      addTearDown(cubit.close);

      await cubit.loadWalletWithRatesAndFees();

      expect(cubit.state.selectedInputOutpoints, {(txId: 'missing', vout: 0)});
      expect(cubit.state.selectedUtxos, isEmpty);
      expect(cubit.state.selectedInputsUnavailable, isTrue);
      expect(cubit.state.maxAvailableBalanceSat, 0);
      expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());

      cubit.clearFailure();
      expect(await cubit.createTransaction(), isFalse);
      expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
      verifyNever(
        () => prepareBitcoinSendUsecase.execute(
          walletId: any(named: 'walletId'),
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: any(named: 'selectedOnly'),
          replaceByFee: any(named: 'replaceByFee'),
        ),
      );
    });

    test('does not fall back to surviving coins after a refresh', () async {
      final wallet = _bitcoinLocalWallet();
      final first = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'first',
        sats: 75000,
      );
      final second = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'second',
        sats: 50000,
      );
      stubSweepLoad(wallet: wallet, utxos: [first, second]);
      final cubit = buildCubit(
        wallet: wallet,
        initialSelectedOutpoints: const {
          (txId: 'first', vout: 0),
          (txId: 'second', vout: 0),
        },
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok([first]));

      await cubit.loadUtxos();

      expect(cubit.state.selectedInputOutpoints, {
        (txId: 'first', vout: 0),
        (txId: 'second', vout: 0),
      });
      expect(cubit.state.selectedUtxos, isEmpty);
      expect(cubit.state.selectedInputsUnavailable, isTrue);
      expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());

      cubit.clearFailure();
      expect(await cubit.createTransaction(), isFalse);
      verifyNever(
        () => prepareBitcoinSendUsecase.execute(
          walletId: any(named: 'walletId'),
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: any(named: 'selectedOnly'),
          replaceByFee: any(named: 'replaceByFee'),
        ),
      );
    });
  });

  group('SendCubit selected-coin sweep', () {
    test(
      'reports a missing wallet before constructing a transaction',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          SendState(
            bitcoinFeesList: _sweepFeeOptions,
            liquidFeesList: _sweepFeeOptions,
          ),
        );

        await cubit.createTransaction();

        expect(cubit.state.failure, isA<SendTransactionBuildFailure>());
        expect(cubit.state.buildingTransaction, isFalse);
        expect(cubit.state.unsignedPsbt, isNull);
      },
    );

    test('sets sweep intent before wallet loading completes', () async {
      final wallet = _bitcoinLocalWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      final walletsCompleter =
          Completer<Result<List<SendSource>, SendFailure>>();
      when(() => loadSources.execute())
          .thenAnswer((_) => walletsCompleter.future);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);

      final load = cubit.loadWalletWithRatesAndFees();

      expect(cubit.state.isSweep, isTrue);
      expect(cubit.state.selectedInputsUnavailable, isTrue);
      when(
        () => detectBitcoinStringUsecase.execute(
          data: 'bitcoin:bc1qrecipient?amount=0.0005',
        ),
      ).thenAnswer(
        (_) async => const PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: 'bitcoin:bc1qrecipient?amount=0.0005',
          address: 'bc1qrecipient',
          amountSat: 50000,
        ),
      );
      await cubit.scanAndContinue('bitcoin:bc1qrecipient?amount=0.0005');
      expect(cubit.state.paymentRequest, isNull);
      verifyNever(
        () => prepareBitcoinSendUsecase.execute(
          walletId: any(named: 'walletId'),
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: any(named: 'replaceByFee'),
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: any(named: 'selectedOnly'),
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      );

      walletsCompleter.complete(Ok([wallet]));
      await load;
      expect(cubit.state.selectedInputsUnavailable, isFalse);
      expect(cubit.state.selectedUtxos, [selected]);
    });

    test('initializes with exactly the requested spendable coins', () async {
      final wallet = _bitcoinLocalWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      final other = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'other',
        sats: 225000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected, other]);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);

      await cubit.loadWalletWithRatesAndFees();

      expect(cubit.state.isSweep, isTrue);
      expect(cubit.state.selectedUtxos, [selected]);
      expect(cubit.state.spendableBalanceSat, 75000);
      expect(cubit.state.amount, '75000');
      expect(cubit.state.willAttemptPayjoin, isFalse);
      expect(cubit.state.failure, isNull);
    });

    test('keeps the selected-input wallet fixed', () async {
      final wallet = _bitcoinLocalWallet();
      final otherWallet = _bitcoinWallet(balanceSat: 500000);
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();
      cubit.setStateForTest(
        cubit.state.copyWith(wallets: [wallet, otherWallet]),
      );

      await cubit.updateSelectedWallet(otherWallet);

      expect(cubit.state.selectedBitcoinWallet, wallet);
      expect(cubit.state.selectedUtxos, [selected]);
      expect(cubit.state.selectableWallets, [wallet]);
    });

    test('reports unavailable when a requested coin is missing', () async {
      final wallet = _bitcoinLocalWallet();
      stubSweepLoad(wallet: wallet, utxos: const []);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'missing', vout: 1)},
      );
      addTearDown(cubit.close);

      await cubit.loadWalletWithRatesAndFees();

      expect(cubit.state.selectedUtxos, isEmpty);
      expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
    });

    test('rejects a BIP21 request that specifies an amount', () async {
      final wallet = _bitcoinLocalWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();

      when(
        () => detectBitcoinStringUsecase.execute(
          data: 'bitcoin:bc1qrecipient?amount=0.0005',
        ),
      ).thenAnswer(
        (_) async => const PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: 'bitcoin:bc1qrecipient?amount=0.0005',
          address: 'bc1qrecipient',
          amountSat: 50000,
        ),
      );
      await cubit.scanAndContinue('bitcoin:bc1qrecipient?amount=0.0005');

      expect(cubit.state.step, SendStep.address);
      expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
      verifyNever(
        () => prepareBitcoinSendUsecase.execute(
          walletId: any(named: 'walletId'),
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: any(named: 'replaceByFee'),
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: any(named: 'selectedOnly'),
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      );
    });

    test('preserves the label from an amountless BIP21 request', () async {
      final wallet = _bitcoinLocalWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: true,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer(
        (_) async => Ok((
          unsignedPsbt: 'unsigned',
          txSize: 110,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(74000)],
        )),
      );
      when(
        () =>
            signBitcoinTxUsecase.execute(psbt: 'unsigned', walletId: wallet.id),
      ).thenAnswer((_) async => (signedPsbt: 'signed', txSize: 110));
      when(
        () => calculateBitcoinAbsoluteFeesUsecase.execute(
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async => 1000);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();

      when(
        () => detectBitcoinStringUsecase.execute(
          data: 'bitcoin:bc1qrecipient?label=rent',
        ),
      ).thenAnswer(
        (_) async => const PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: 'bitcoin:bc1qrecipient?label=rent',
          address: 'bc1qrecipient',
          label: 'rent',
        ),
      );
      await cubit.scanAndContinue('bitcoin:bc1qrecipient?label=rent');

      expect(cubit.state.label, 'rent');
      expect(cubit.state.step, SendStep.confirm);
    });

    test(
      'reports unavailable when a selected input is reserved during build',
      () async {
        final wallet = _bitcoinLocalWallet();
        final selected = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'selected',
          sats: 75000,
        );
        stubSweepLoad(wallet: wallet, utxos: [selected]);
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: true,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenAnswer(
          (_) async => const Err(SendSelectedCoinsUnavailableFailure()),
        );
        final cubit = buildCubit(
          wallet: wallet,
          initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
        );
        addTearDown(cubit.close);
        await cubit.loadWalletWithRatesAndFees();

        cubit.setStateForTest(
          cubit.state.copyWith(
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'bc1qrecipient',
              isTestnet: false,
            ),
            confirmedAmountSat: 75000,
            unsignedPsbt: 'stale-unsigned',
            signedBitcoinPsbt: 'stale-psbt',
            signedBitcoinTx: 'stale-tx',
          ),
        );

        await cubit.createTransaction();

        expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
        expect(cubit.state.unsignedPsbt, isNull);
        expect(cubit.state.signedBitcoinPsbt, isNull);
        expect(cubit.state.signedBitcoinTx, isNull);
      },
    );

    test(
      'failed RBF rebuild clears the previously signed transaction',
      () async {
        final wallet = _bitcoinLocalWallet();
        final selected = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'selected',
          sats: 75000,
        );
        stubSweepLoad(wallet: wallet, utxos: [selected]);
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: false,
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: true,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenThrow(
          InsufficientFundsException('selected input cannot cover fee'),
        );
        final cubit = buildCubit(
          wallet: wallet,
          initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
        );
        addTearDown(cubit.close);
        await cubit.loadWalletWithRatesAndFees();
        cubit.setStateForTest(
          cubit.state.copyWith(
            step: SendStep.confirm,
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'bc1qrecipient',
              isTestnet: false,
            ),
            confirmedAmountSat: 74000,
            unsignedPsbt: 'old-unsigned',
            signedBitcoinPsbt: 'old-signed',
          ),
        );

        await cubit.replaceByFeeChanged(false);

        expect(
          cubit.state.failure,
          isA<SendSelectedCoinsInsufficientFailure>(),
        );
        expect(cubit.state.unsignedPsbt, isNull);
        expect(cubit.state.signedBitcoinPsbt, isNull);
      },
    );

    test('ignores an older sweep build after a newer rebuild fails', () async {
      final wallet = _bitcoinLocalWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      final olderBuildStarted = Completer<void>();
      final olderBuildResult =
          Completer<Result<PreparedBitcoinSend, SendFailure>>();
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: true,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer((_) {
        olderBuildStarted.complete();
        return olderBuildResult.future;
      });
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: false,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: true,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenThrow(
        InsufficientFundsException('selected input cannot cover fee'),
      );
      when(
        () => calculateBitcoinAbsoluteFeesUsecase.execute(
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async => 1000);
      when(
        () => signBitcoinTxUsecase.execute(
          psbt: any(named: 'psbt'),
          walletId: wallet.id,
        ),
      ).thenAnswer((_) async => (signedPsbt: 'older-signed', txSize: 110));
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();
      cubit.setStateForTest(
        cubit.state.copyWith(
          step: SendStep.confirm,
          paymentRequest: const PaymentRequest.bitcoin(
            address: 'bc1qrecipient',
            isTestnet: false,
          ),
          confirmedAmountSat: 74000,
        ),
      );

      final olderBuild = cubit.createTransaction();
      await olderBuildStarted.future;
      await cubit.replaceByFeeChanged(false);
      olderBuildResult.complete(
        Ok((
          unsignedPsbt: 'older-unsigned',
          txSize: 110,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(74000)],
        )),
      );
      await olderBuild;

      expect(cubit.state.replaceByFee, isFalse);
      expect(cubit.state.failure, isA<SendSelectedCoinsInsufficientFailure>());
      expect(cubit.state.unsignedPsbt, isNull);
      expect(cubit.state.signedBitcoinPsbt, isNull);
      verifyNever(
        () => signBitcoinTxUsecase.execute(
          psbt: any(named: 'psbt'),
          walletId: wallet.id,
        ),
      );
    });

    test('revalidates selected coins before broadcasting', () async {
      final wallet = _bitcoinLocalWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();
      cubit.setStateForTest(
        cubit.state.copyWith(
          step: SendStep.confirm,
          paymentRequest: const PaymentRequest.bitcoin(
            address: 'bc1qrecipient',
            isTestnet: false,
          ),
          confirmedAmountSat: 74000,
          unsignedPsbt: 'unsigned',
          signedBitcoinPsbt: 'signed',
        ),
      );
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok(const []));

      await cubit.onConfirmTransactionClicked();

      expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
      expect(cubit.state.unsignedPsbt, isNull);
      expect(cubit.state.signedBitcoinPsbt, isNull);
      expect(cubit.state.signedBitcoinTx, isNull);
      verifyNever(
        () => broadcastBitcoinTxUsecase.execute(
          any(),
          isPsbt: any(named: 'isPsbt'),
          network: any(named: 'network'),
        ),
      );
    });

    test('rejects a newly Payjoin-reserved coin before broadcasting', () async {
      final wallet = _bitcoinLocalWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();
      cubit.setStateForTest(
        cubit.state.copyWith(
          step: SendStep.confirm,
          paymentRequest: const PaymentRequest.bitcoin(
            address: 'bc1qrecipient',
            isTestnet: false,
          ),
          confirmedAmountSat: 74000,
          unsignedPsbt: 'unsigned',
          signedBitcoinPsbt: 'signed',
        ),
      );
      when(
        () =>
            payjoinSessions.reservedOutpoints(network: BitcoinNetwork.mainnet),
      ).thenAnswer(
        (_) async => const Ok(<Outpoint>{(txId: 'selected', vout: 0)}),
      );

      await cubit.onConfirmTransactionClicked();

      expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
      expect(cubit.state.unsignedPsbt, isNull);
      expect(cubit.state.signedBitcoinPsbt, isNull);
      verifyNever(
        () => broadcastBitcoinTxUsecase.execute(
          any(),
          isPsbt: any(named: 'isPsbt'),
          network: any(named: 'network'),
        ),
      );
    });

    test('drains only the selected coins and signs locally', () async {
      final wallet = _bitcoinLocalWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      final other = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'other',
        sats: 225000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected, other]);
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: true,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer(
        (_) async => Ok((
          unsignedPsbt: 'unsigned',
          txSize: 110,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(74000)],
        )),
      );
      when(
        () =>
            signBitcoinTxUsecase.execute(psbt: 'unsigned', walletId: wallet.id),
      ).thenAnswer((_) async => (signedPsbt: 'signed', txSize: 110));
      when(
        () => calculateBitcoinAbsoluteFeesUsecase.execute(
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async => 1000);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();

      when(() => detectBitcoinStringUsecase.execute(data: 'bc1qrecipient'))
          .thenAnswer(
            (_) async => const PaymentRequest.bitcoin(
              address: 'bc1qrecipient',
              isTestnet: false,
            ),
          );
      await cubit.scanAndContinue('bc1qrecipient');

      final captured = verify(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: captureAny(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: captureAny(named: 'selectedInputs'),
          selectedOnly: true,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).captured;
      final recipients = captured[0] as List<BitcoinTransactionRecipient>;
      final selectedInputs = captured[1] as List<WalletUtxo>;
      expect(recipients.single.address, 'bc1qrecipient');
      expect(recipients.single.receivesRemainder, isTrue);
      expect(selectedInputs, [selected]);
      verify(
        () =>
            signBitcoinTxUsecase.execute(psbt: 'unsigned', walletId: wallet.id),
      ).called(1);
      expect(cubit.state.step, SendStep.confirm);
      expect(cubit.state.confirmedAmountSat, 74000);
      expect(cubit.state.signedBitcoinPsbt, 'signed');
    });

    test(
      'builds fixed and remainder outputs from exactly selected coins',
      () async {
        final wallet = _bitcoinLocalWallet();
        final selected = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'selected',
          sats: 75000,
        );
        stubSweepLoad(wallet: wallet, utxos: [selected]);
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: true,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenAnswer(
          (_) async => Ok((
            unsignedPsbt: 'unsigned-multi-sweep',
            txSize: 140,
            isToSelf: false,
            recipientAmountsSat: [Sats.fromInt(10000), Sats.fromInt(64000)],
          )),
        );
        when(
          () => signBitcoinTxUsecase.execute(
            psbt: 'unsigned-multi-sweep',
            walletId: wallet.id,
          ),
        ).thenAnswer((_) async => (signedPsbt: 'signed', txSize: 140));
        when(
          () => calculateBitcoinAbsoluteFeesUsecase.execute(
            psbt: any(named: 'psbt'),
          ),
        ).thenAnswer((_) async => 1000);
        final cubit = buildCubit(
          wallet: wallet,
          initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
        );
        addTearDown(cubit.close);
        await cubit.loadWalletWithRatesAndFees();
        cubit.setStateForTest(
          cubit.state.copyWith(
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'bc1qfixed',
              isTestnet: false,
            ),
            step: SendStep.amount,
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfixed',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
              (
                id: 1,
                address: 'bc1qremaining',
                amount: '',
                receivesRemainder: true,
                isValid: true,
              ),
            ],
          ),
        );

        await cubit.createTransaction();

        final captured = verify(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: captureAny(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: captureAny(named: 'selectedInputs'),
            selectedOnly: true,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).captured;
        final recipients = captured[0] as List<BitcoinTransactionRecipient>;
        final selectedInputs = captured[1] as List<WalletUtxo>;
        expect(recipients.map((recipient) => recipient.amountSat), [
          Sats.fromInt(10000),
          null,
        ]);
        expect(selectedInputs, [selected]);
        expect(cubit.state.recipientAmountsSat, [10000, 64000]);
        expect(cubit.state.signedBitcoinPsbt, 'signed');
      },
    );

    test(
      'transfers the sweep remainder without copying the sweep total',
      () async {
        final wallet = _bitcoinLocalWallet();
        final selected = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'selected',
          sats: 75000,
        );
        stubSweepLoad(wallet: wallet, utxos: [selected]);
        when(() => detectBitcoinStringUsecase.execute(data: 'bc1qfirst'))
            .thenAnswer(
              (_) async => const PaymentRequest.bitcoin(
                address: 'bc1qfirst',
                isTestnet: false,
              ),
            );
        when(() => detectBitcoinStringUsecase.execute(data: 'bc1qsecond'))
            .thenAnswer(
              (_) async => const PaymentRequest.bitcoin(
                address: 'bc1qsecond',
                isTestnet: false,
              ),
            );
        final cubit = buildCubit(
          wallet: wallet,
          initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
        );
        addTearDown(cubit.close);

        await cubit.loadWalletWithRatesAndFees();
        cubit.onChangedText('bc1qfirst');
        expect(await cubit.addRecipient(), isTrue);
        await cubit.recipientAddressChanged(1, 'bc1qsecond');

        expect(cubit.state.amount, '75000');
        expect(cubit.state.recipientDrafts.first.amount, isEmpty);

        cubit.setRemainderRecipient(1, true);

        expect(cubit.state.recipientDrafts.first.amount, isEmpty);
        expect(cubit.state.recipientDrafts.first.receivesRemainder, isFalse);
        expect(cubit.state.recipientDrafts[1].receivesRemainder, isTrue);
      },
    );

    test('leaves watch-only drains unsigned for PSBT export', () async {
      final wallet = _bitcoinWatchOnlyWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 75000,
      );
      stubSweepLoad(wallet: wallet, utxos: [selected]);
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: true,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer(
        (_) async => Ok((
          unsignedPsbt: 'unsigned',
          txSize: 110,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(74000)],
        )),
      );
      when(() => calculateBitcoinAbsoluteFeesUsecase.execute(psbt: 'unsigned'))
          .thenAnswer((_) async => 1000);
      final cubit = buildCubit(
        wallet: wallet,
        initialSweepOutpoints: const {(txId: 'selected', vout: 0)},
      );
      addTearDown(cubit.close);
      await cubit.loadWalletWithRatesAndFees();

      when(() => detectBitcoinStringUsecase.execute(data: 'bc1qrecipient'))
          .thenAnswer(
            (_) async => const PaymentRequest.bitcoin(
              address: 'bc1qrecipient',
              isTestnet: false,
            ),
          );
      await cubit.scanAndContinue('bc1qrecipient');

      verifyNever(
        () => signBitcoinTxUsecase.execute(
          psbt: any(named: 'psbt'),
          walletId: any(named: 'walletId'),
        ),
      );
      expect(cubit.state.step, SendStep.confirm);
      expect(cubit.state.unsignedPsbt, 'unsigned');
      expect(cubit.state.signedBitcoinPsbt, isNull);
    });
  });

  group('SendCubit multi-recipient sends', () {
    SendState readyState(SendSource wallet) => SendState(
      sendType: SendType.bitcoin,
      selectedWallet: SendWalletBitcoin(wallet),
      paymentRequest: const PaymentRequest.bitcoin(
        address: 'bc1qfirst',
        isTestnet: false,
      ),
      bitcoinUnit: BitcoinUnit.sats,
      inputAmountCurrencyCode: BitcoinUnit.sats.code,
      bitcoinFeesList: _sweepFeeOptions,
      liquidFeesList: _sweepFeeOptions,
      recipientDrafts: const [
        (
          id: 0,
          address: 'bc1qfirst',
          amount: '10000',
          receivesRemainder: false,
          isValid: true,
        ),
        (
          id: 1,
          address: 'bc1qsecond',
          amount: '20000',
          receivesRemainder: false,
          isValid: true,
        ),
      ],
      confirmedAmountSat: 30000,
    );

    test(
      'rejects amount confirmation when the wallet is unavailable',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(_bitcoinLocalWallet()).copyWith(selectedWallet: null),
        );

        await cubit.onAmountConfirmed();

        expect(cubit.state.failure, isA<SendTransactionBuildFailure>());
        expect(cubit.state.amountConfirmedClicked, isFalse);
        expect(cubit.state.unsignedPsbt, isNull);
      },
    );

    test('rejects a build when the wallet is unavailable', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(_bitcoinLocalWallet()).copyWith(selectedWallet: null),
      );

      expect(await cubit.createTransaction(), isFalse);

      expect(cubit.state.failure, isA<SendTransactionBuildFailure>());
      expect(cubit.state.buildingTransaction, isFalse);
      expect(cubit.state.unsignedPsbt, isNull);
    });

    test('returns from multi-recipient sweep confirmation to amounts', () {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(_bitcoinLocalWallet()).copyWith(
          step: SendStep.confirm,
          sweepOutpoints: const {(txId: 'selected', vout: 0)},
        ),
      );

      cubit.backClicked();

      expect(cubit.state.step, SendStep.amount);
    });

    void stubMultiRecipientBuild(SendSource wallet) {
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: false,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer(
        (_) async => Ok((
          unsignedPsbt: 'unsigned',
          txSize: 140,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(10000), Sats.fromInt(20000)],
        )),
      );
      when(
        () => calculateBitcoinAbsoluteFeesUsecase.execute(
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async => 100);
    }

    test(
      'builds added recipients after leaving an earlier chain swap',
      () async {
        final wallet = _bitcoinLocalWallet();
        final staleSwap = boltz.Swap.chain(
          id: 'stale',
          keyIndex: 0,
          type: boltz.SwapType.bitcoinToLiquid,
          status: boltz.SwapStatus.pending,
          network: BitcoinNetwork.mainnet,
          creationTime: DateTime.utc(2026),
          sendWalletId: wallet.id,
          paymentAddress: 'bc1qstaleswap',
          paymentAmount: 50000,
          receiveWalletId: 'liquid-wallet',
        ) as boltz.ChainSwap;
        stubMultiRecipientBuild(wallet);
        when(
          () => signBitcoinTxUsecase.execute(
            psbt: 'unsigned',
            walletId: wallet.id,
          ),
        ).thenAnswer((_) async => (signedPsbt: 'signed', txSize: 140));
        when(
          () => verifyChainSwapAmountSendUsecase.execute(
            psbtOrPset: any(named: 'psbtOrPset'),
            swap: staleSwap,
            walletId: any(named: 'walletId'),
          ),
        ).thenAnswer((_) async {});
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(wallet).copyWith(
            step: SendStep.confirm,
            chainSwap: staleSwap,
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
            ],
            recipientAmountsSat: const [10000],
          ),
        );

        cubit.backClicked();
        expect(await cubit.addRecipient(), isTrue);
        cubit.setStateForTest(
          cubit.state.copyWith(
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
              (
                id: 1,
                address: 'bc1qsecond',
                amount: '20000',
                receivesRemainder: false,
                isValid: true,
              ),
            ],
          ),
        );

        expect(await cubit.createTransaction(), isTrue);

        final recipients =
            verify(
                  () => prepareBitcoinSendUsecase.execute(
                    walletId: wallet.id,
                    recipients: captureAny(named: 'recipients'),
                    networkFee: any(named: 'networkFee'),
                    replaceByFee: true,
                    selectedInputs: any(named: 'selectedInputs'),
                    selectedOnly: false,
                    hasFrozenInputs: any(named: 'hasFrozenInputs'),
                  ),
                ).captured.single
                as List<BitcoinTransactionRecipient>;
        expect(recipients.map((recipient) => recipient.address), [
          'bc1qfirst',
          'bc1qsecond',
        ]);
        expect(cubit.state.chainSwap, isNull);
        verifyNever(
          () => verifyChainSwapAmountSendUsecase.execute(
            psbtOrPset: any(named: 'psbtOrPset'),
            swap: staleSwap,
            walletId: any(named: 'walletId'),
          ),
        );
      },
    );

    test('stops an earlier order watcher when adding a recipient', () async {
      final wallet = _bitcoinLocalWallet();
      final quote = _MockOrderSwapQuote();
      final activeOrder = _MockOrderSwapRecord();
      final staleUpdate = _MockOrderSwapRecord();
      const invoice = PaymentRequest.bolt11(
        invoice: 'lnbc1-invoice',
        amountSat: 50000,
        paymentHash: 'hash',
        expiresAt: 2000000000,
        isTestnet: false,
      );
      final orderEvents =
          StreamController<Result<OrderSwapRecord, SendFailure>>.broadcast();
      addTearDown(orderEvents.close);
      when(() => quote.inAmountSat).thenReturn(BigInt.from(50100));
      when(() => activeOrder.localId).thenReturn('order-1');
      when(() => activeOrder.localPayinTransactionId).thenReturn(null);
      when(() => activeOrder.localStatus)
          .thenReturn(OrderSwapLocalStatus.payoutInProgress);
      when(() => activeOrder.order).thenReturn(null);
      when(() => staleUpdate.localStatus)
          .thenReturn(OrderSwapLocalStatus.payoutInProgress);
      when(
        () => getSendSwapQuoteUsecase.execute(
          wallet: wallet,
          amountSat: BigInt.from(50000),
        ),
      ).thenAnswer((_) async => Ok(quote));
      when(
        () => createSendSwapUsecase.execute(
          walletId: wallet.id,
          invoice: invoice as Bolt11PaymentRequest,
          amountSat: 50000,
          quote: quote,
          note: '',
        ),
      ).thenAnswer((_) async => Ok(activeOrder));
      when(() => watchSendSwapUsecase.execute('order-1'))
          .thenAnswer((_) => orderEvents.stream);
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          step: SendStep.confirm,
          sendType: SendType.lightning,
          selectedWallet: SendWalletBitcoin(wallet),
          paymentRequest: invoice,
          amount: '50000',
          inputAmountCurrencyCode: BitcoinUnit.sats.code,
        ),
      );

      await cubit.onAmountConfirmed();
      expect(orderEvents.hasListener, isTrue);
      expect(cubit.state.lightningOrder, activeOrder);

      cubit.setStateForTest(
        readyState(wallet).copyWith(lightningOrder: activeOrder),
      );
      expect(await cubit.addRecipient(), isTrue);
      expect(orderEvents.hasListener, isFalse);
      expect(cubit.state.lightningOrder, isNull);

      orderEvents.add(Ok(staleUpdate));
      await pumpEventQueue();

      expect(cubit.state.lightningOrder, isNull);
    });

    test('ignores an address result after the cubit closes', () async {
      final detected = Completer<PaymentRequest>();
      when(() => detectBitcoinStringUsecase.execute(data: 'bc1qsecond'))
          .thenAnswer((_) => detected.future);
      final cubit = buildCubit();
      cubit.setStateForTest(readyState(_bitcoinLocalWallet()));

      final update = cubit.recipientAddressChanged(1, 'bc1qsecond');
      await pumpEventQueue();
      await cubit.close();
      detected.complete(
        const PaymentRequest.bitcoin(address: 'bc1qsecond', isTestnet: false),
      );

      await expectLater(update, completes);
    });

    test('selecting a remainder recipient transfers the designation', () {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(_bitcoinLocalWallet()).copyWith(
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qfirst',
              amount: '10000',
              receivesRemainder: true,
              isValid: true,
            ),
            (
              id: 1,
              address: 'bc1qsecond',
              amount: '20000',
              receivesRemainder: false,
              isValid: true,
            ),
          ],
        ),
      );

      cubit.setRemainderRecipient(1, true);

      expect(
        cubit.state.recipientDrafts
            .where((recipient) => recipient.receivesRemainder)
            .map((recipient) => recipient.id),
        [1],
      );
    });

    test('removing the remainder recipient clears max state', () {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(_bitcoinLocalWallet()).copyWith(
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qfirst',
              amount: '10000',
              receivesRemainder: false,
              isValid: true,
            ),
            (
              id: 1,
              address: 'bc1qsecond',
              amount: '',
              receivesRemainder: true,
              isValid: true,
            ),
          ],
        ),
      );

      cubit.removeRecipient(1);

      expect(cubit.state.recipientDrafts, hasLength(1));
      expect(cubit.state.hasRemainderRecipient, isFalse);
      expect(cubit.state.isMaxSend, isFalse);
    });

    test('changing currency keeps the multi-recipient remainder', () async {
      when(() => send.exchangeRate(currencyCode: 'USD'))
          .thenAnswer((_) async => const Ok(50000.0));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(_bitcoinLocalWallet()).copyWith(
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qfirst',
              amount: '10000',
              receivesRemainder: false,
              isValid: true,
            ),
            (
              id: 1,
              address: 'bc1qsecond',
              amount: '',
              receivesRemainder: true,
              isValid: true,
            ),
          ],
        ),
      );

      await cubit.onCurrencyChanged('USD');

      expect(cubit.state.hasRemainderRecipient, isTrue);
      expect(cubit.state.isMaxSend, isTrue);
      expect(cubit.state.recipientDrafts.first.amount, isEmpty);
    });

    test(
      'prefills an amount-bearing BIP21 for an additional recipient',
      () async {
        const uri = 'bitcoin:bc1qsecond?amount=0.0005';
        when(() => detectBitcoinStringUsecase.execute(data: uri)).thenAnswer(
          (_) async => const PaymentRequest.bip21(
            network: BitcoinNetwork.mainnet,
            uri: uri,
            address: 'bc1qsecond',
            amountSat: 50000,
          ),
        );
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(_bitcoinLocalWallet()).copyWith(
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
              (
                id: 1,
                address: 'bc1qsecond',
                amount: '',
                receivesRemainder: true,
                isValid: true,
              ),
            ],
          ),
        );

        await cubit.recipientAddressChanged(1, uri);

        expect(cubit.state.recipientDrafts[1], (
          id: 1,
          address: 'bc1qsecond',
          amount: '50000',
          receivesRemainder: false,
          isValid: true,
        ));
        expect(
          cubit.state.bitcoinTransactionRecipients.map(
            (recipient) => recipient.amountSat,
          ),
          [Sats.fromInt(10000), Sats.fromInt(50000)],
        );
        expect(cubit.state.qrAmountRecipientIds, {1});
        cubit.setStateForTest(
          cubit.state.copyWith(isWalletManuallySelected: true),
        );
        await cubit.recipientAmountChanged(1, '60000');
        expect(cubit.state.qrAmountRecipientIds, {1});
        expect(cubit.state.recipientDrafts[1].amount, '60000');
        await cubit.recipientAddressChanged(1, '');
        expect(cubit.state.qrAmountRecipientIds, isEmpty);
      },
    );

    test(
      'preserves fixed amounts when an embedded amount replaces fiat input',
      () async {
        const uri = 'bitcoin:bc1qsecond?amount=0.0005';
        when(() => detectBitcoinStringUsecase.execute(data: uri)).thenAnswer(
          (_) async => const PaymentRequest.bip21(
            network: BitcoinNetwork.mainnet,
            uri: uri,
            address: 'bc1qsecond',
            amountSat: 50000,
          ),
        );
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(_bitcoinLocalWallet()).copyWith(
            bitcoinUnit: BitcoinUnit.btc,
            inputAmountCurrencyCode: 'USD',
            exchangeRate: 50000,
            amount: '5.00',
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '5.00',
                receivesRemainder: false,
                isValid: true,
              ),
              (
                id: 1,
                address: '',
                amount: '',
                receivesRemainder: true,
                isValid: false,
              ),
            ],
          ),
        );

        await cubit.recipientAddressChanged(1, uri);

        expect(cubit.state.inputAmountCurrencyCode, BitcoinUnit.btc.code);
        expect(cubit.state.amount, '0.00010000');
        expect(
          cubit.state.recipientDrafts.map((recipient) => recipient.amount),
          ['0.00010000', '0.00050000'],
        );
        expect(cubit.state.recipientDrafts[1].receivesRemainder, isFalse);
      },
    );

    test('rejects an amount-bearing BIP21 during a sweep', () async {
      const uri = 'bitcoin:bc1qsecond?amount=0.0005';
      when(() => detectBitcoinStringUsecase.execute(data: uri)).thenAnswer(
        (_) async => const PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: uri,
          address: 'bc1qsecond',
          amountSat: 50000,
        ),
      );
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(_bitcoinLocalWallet()).copyWith(
          sweepOutpoints: const {(txId: 'selected', vout: 0)},
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qfirst',
              amount: '',
              receivesRemainder: true,
              isValid: true,
            ),
            (
              id: 1,
              address: '',
              amount: '',
              receivesRemainder: false,
              isValid: false,
            ),
          ],
        ),
      );

      await cubit.recipientAddressChanged(1, uri);

      expect(cubit.state.recipientDrafts[1].address, uri);
      expect(cubit.state.recipientDrafts[1].amount, isEmpty);
      expect(cubit.state.recipientDrafts[1].isValid, isFalse);
    });

    test('rejects an additional recipient on another network', () async {
      when(() => detectBitcoinStringUsecase.execute(data: 'tb1qsecond'))
          .thenAnswer(
            (_) async => const PaymentRequest.bitcoin(
              address: 'tb1qsecond',
              isTestnet: true,
            ),
          );
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(readyState(_bitcoinLocalWallet()));

      await cubit.recipientAddressChanged(1, 'tb1qsecond');

      expect(cubit.state.recipientDrafts[1].isValid, isFalse);
      await cubit.onAmountConfirmed();
      verifyNever(
        () => prepareBitcoinSendUsecase.execute(
          walletId: any(named: 'walletId'),
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: any(named: 'replaceByFee'),
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: any(named: 'selectedOnly'),
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      );
    });

    test(
      'keeps a secondary remainder when the primary address changes',
      () async {
        when(() => detectBitcoinStringUsecase.execute(data: 'bc1qnewfirst'))
            .thenAnswer(
              (_) async => const PaymentRequest.bitcoin(
                address: 'bc1qnewfirst',
                isTestnet: false,
              ),
            );
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(_bitcoinLocalWallet()).copyWith(
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
              (
                id: 1,
                address: 'bc1qsecond',
                amount: '',
                receivesRemainder: true,
                isValid: true,
              ),
            ],
          ),
        );

        cubit.onChangedText('bc1qnewfirst');

        expect(cubit.state.recipientDrafts.first.address, 'bc1qnewfirst');
        expect(cubit.state.recipientDrafts[1].receivesRemainder, isTrue);
        expect(cubit.state.sendMax, isFalse);
        expect(cubit.state.isMaxSend, isTrue);
      },
    );

    test(
      'keeps additional recipients while the primary address is incomplete',
      () async {
        when(() => detectBitcoinStringUsecase.execute(data: any(named: 'data')))
            .thenAnswer(
              (_) async => throw const FormatException('incomplete address'),
            );
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(_bitcoinLocalWallet()).copyWith(
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
              (
                id: 1,
                address: 'bc1qsecond',
                amount: '',
                receivesRemainder: true,
                isValid: true,
              ),
            ],
            recipientAmountsSat: const [10000, 989000],
          ),
        );

        cubit.onChangedText('bc1qincomplete');
        cubit.onChangedText('bc1qincomplete2');

        expect(cubit.state.recipientDrafts, hasLength(2));
        expect(cubit.state.recipientDrafts.first.address, 'bc1qincomplete2');
        expect(cubit.state.recipientDrafts.first.isValid, isFalse);
        expect(cubit.state.recipientDrafts[1].address, 'bc1qsecond');
        expect(cubit.state.recipientDrafts[1].receivesRemainder, isTrue);
        expect(cubit.state.recipientAmountsSat, isEmpty);

        when(() => detectBitcoinStringUsecase.execute(data: 'bc1qnewfirst'))
            .thenAnswer(
              (_) async => const PaymentRequest.bitcoin(
                address: 'bc1qnewfirst',
                isTestnet: false,
              ),
            );
        cubit.onChangedText('bc1qnewfirst');

        expect(cubit.state.recipientDrafts, hasLength(2));
        expect(cubit.state.recipientDrafts.first.isValid, isFalse);
        expect(await cubit.addRecipient(), isTrue);

        expect(cubit.state.recipientDrafts, hasLength(3));
        expect(cubit.state.recipientDrafts.first.isValid, isTrue);
        expect(cubit.state.recipientDrafts[1].address, 'bc1qsecond');
      },
    );

    test('does not restore an incompatible wallet from a stale sync', () async {
      final bitcoinWallet = _bitcoinLocalWallet();
      final liquidWallet = _liquidWallet(balanceSat: 1000000);
      final liquidSyncs =
          StreamController<Result<SendSource?, SendFailure>>.broadcast();
      final bitcoinUtxos = Completer<List<WalletUtxo>>();
      addTearDown(liquidSyncs.close);
      when(() => coins.load(walletId: liquidWallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(() => coins.load(walletId: bitcoinWallet.id))
          .thenAnswer((_) async => Ok(await bitcoinUtxos.future));
      when(() => consolidation.isRequired(liquidWallet.id))
          .thenAnswer((_) async => const Ok(false));
      when(() => loadSources.watchFinished(liquidWallet.key))
          .thenAnswer((_) => liquidSyncs.stream);
      when(() => loadSources.watchFinished(bitcoinWallet.key))
          .thenAnswer((_) => const Stream.empty());
      when(
        () => bestWalletUsecase.execute(
          wallets: [bitcoinWallet],
          request: any(named: 'request'),
          amountSat: any(named: 'amountSat'),
        ),
      ).thenReturn(Ok(bitcoinWallet));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      await cubit.updateSelectedWallet(liquidWallet);
      cubit.setStateForTest(
        SendState(
          sendType: SendType.bitcoin,
          selectedWallet: SendWalletBitcoin(liquidWallet),
          wallets: [liquidWallet, bitcoinWallet],
          paymentRequest: const PaymentRequest.bitcoin(
            address: 'bc1qfirst',
            isTestnet: false,
          ),
          bitcoinUnit: BitcoinUnit.sats,
          inputAmountCurrencyCode: BitcoinUnit.sats.code,
          bitcoinFeesList: _sweepFeeOptions,
          liquidFeesList: _sweepFeeOptions,
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qfirst',
              amount: '10000',
              receivesRemainder: false,
              isValid: true,
            ),
          ],
        ),
      );

      final adding = cubit.addRecipient();
      liquidSyncs.add(Ok(liquidWallet));
      bitcoinUtxos.complete(const []);

      expect(await adding, isTrue);
      await pumpEventQueue();
      expect(cubit.state.selectedBitcoinWallet, bitcoinWallet);
      expect(cubit.state.recipientDrafts, hasLength(2));
    });

    test(
      'does not add a recipient after the primary address changes',
      () async {
        final wallet = _bitcoinLocalWallet();
        final bitcoinUtxos = Completer<List<WalletUtxo>>();
        when(
          () => bestWalletUsecase.execute(
            wallets: [wallet],
            request: any(named: 'request'),
            amountSat: any(named: 'amountSat'),
          ),
        ).thenReturn(Ok(wallet));
        when(() => coins.load(walletId: wallet.id))
            .thenAnswer((_) async => Ok(await bitcoinUtxos.future));
        when(() => loadSources.watchFinished(wallet.key))
            .thenAnswer((_) => const Stream.empty());
        when(() => detectBitcoinStringUsecase.execute(data: 'bc1qnewfirst'))
            .thenAnswer(
              (_) async => const PaymentRequest.bitcoin(
                address: 'bc1qnewfirst',
                isTestnet: false,
              ),
            );
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          SendState(
            sendType: SendType.bitcoin,
            wallets: [wallet],
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'bc1qfirst',
              isTestnet: false,
            ),
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
            ],
          ),
        );

        final adding = cubit.addRecipient();
        cubit.onChangedText('bc1qnewfirst');
        bitcoinUtxos.complete(const []);

        expect(await adding, isFalse);
        expect(cubit.state.paymentRequestAddress, 'bc1qnewfirst');
        expect(cubit.state.recipientDrafts, hasLength(1));
        expect(cubit.state.recipientDrafts.single.address, 'bc1qnewfirst');
      },
    );

    test(
      'does not resume address confirmation after the request changes',
      () async {
        final wallet = _bitcoinLocalWallet();
        final bitcoinUtxos = Completer<List<WalletUtxo>>();
        when(
          () => bestWalletUsecase.execute(
            wallets: [wallet],
            request: any(named: 'request'),
            amountSat: any(named: 'amountSat'),
          ),
        ).thenReturn(Ok(wallet));
        when(() => coins.load(walletId: wallet.id))
            .thenAnswer((_) async => Ok(await bitcoinUtxos.future));
        when(() => loadSources.watchFinished(wallet.key))
            .thenAnswer((_) => const Stream.empty());
        when(
          () => detectBitcoinStringUsecase.execute(data: 'tb1qnew'),
        ).thenAnswer(
          (_) async =>
              const PaymentRequest.bitcoin(address: 'tb1qnew', isTestnet: true),
        );
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          SendState(
            wallets: [wallet],
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'bc1qold',
              isTestnet: false,
            ),
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qold',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
            ],
          ),
        );

        final continuing = cubit.continueOnAddressConfirmed();
        cubit.onChangedText('tb1qnew');
        bitcoinUtxos.complete(const []);
        await continuing;

        expect(cubit.state.paymentRequestAddress, 'tb1qnew');
        expect(cubit.state.step, SendStep.address);
        expect(cubit.state.loadingBestWallet, isFalse);
        expect(cubit.state.failure, isNull);
        verifyNever(() => feeEstimates.estimate(any()));
      },
    );

    test(
      'does not add a recipient without a matching Bitcoin wallet',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          SendState(
            sendType: SendType.bitcoin,
            wallets: [_liquidWallet(balanceSat: 1000000)],
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'bc1qfirst',
              isTestnet: false,
            ),
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
            ],
          ),
        );

        expect(await cubit.addRecipient(), isFalse);
        expect(cubit.state.recipientDrafts, hasLength(1));
        expect(cubit.state.failure, isA<SendInsufficientBalanceFailure>());
        verifyNever(
          () => bestWalletUsecase.execute(
            wallets: any(named: 'wallets'),
            request: any(named: 'request'),
            amountSat: any(named: 'amountSat'),
          ),
        );
      },
    );

    test(
      'adds recipients with an explicitly supplied watch-only wallet',
      () async {
        final wallet = _bitcoinWatchOnlyWallet();
        stubSweepLoad(wallet: wallet, utxos: const []);
        when(() => detectBitcoinStringUsecase.execute(data: 'bc1qfirst'))
            .thenAnswer(
              (_) async => const PaymentRequest.bitcoin(
                address: 'bc1qfirst',
                isTestnet: false,
              ),
            );
        when(
          () => bestWalletUsecase.execute(
            wallets: [wallet],
            request: any(named: 'request'),
            amountSat: 0,
          ),
        ).thenReturn(
          const Err<SendSource, SendFailure>(SendInsufficientBalanceFailure()),
        );
        final cubit = buildCubit(wallet: wallet);
        addTearDown(cubit.close);

        await cubit.loadWalletWithRatesAndFees();
        cubit.onChangedText('bc1qfirst');

        expect(await cubit.addRecipient(), isTrue);
        expect(cubit.state.bitcoinRecipientWallets, [wallet]);
        expect(cubit.state.selectedBitcoinWallet, wallet);
        expect(cubit.state.recipientDrafts, hasLength(2));
      },
    );

    test('keeps a multi-recipient BIP21 send on chain', () async {
      final wallet = _bitcoinLocalWallet();
      const request = PaymentRequest.bip21(
        network: BitcoinNetwork.mainnet,
        uri: 'bitcoin:bc1qfirst?lightning=lnbc1invoice',
        address: 'bc1qfirst',
        lightning: 'lnbc1invoice',
      );
      var parsedLightning = false;
      when(
        () => bestWalletUsecase.execute(
          wallets: [wallet],
          request: request,
          amountSat: 30000,
        ),
      ).thenReturn(Ok(wallet));
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(() => loadSources.watchFinished(wallet.key))
          .thenAnswer((_) => const Stream.empty());
      when(() => feeEstimates.estimate(any()))
          .thenAnswer((_) async => Ok(_sweepFeeOptions));
      final cubit = buildCubit(
        parsePaymentRequest: (_) async {
          parsedLightning = true;
          throw StateError('multi-recipient BIP21 must remain on chain');
        },
      );
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(wallet).copyWith(
          wallets: [wallet],
          selectedWallet: null,
          paymentRequest: request,
        ),
      );

      await cubit.continueOnAddressConfirmed();

      expect(parsedLightning, isFalse);
      expect(cubit.state.paymentRequest, request);
      expect(cubit.state.sendType, SendType.bitcoin);
      expect(cubit.state.step, SendStep.amount);
    });

    test('keeps a manually selected wallet when continuing', () async {
      final automaticWallet = _bitcoinLocalWallet();
      final selectedWallet = _bitcoinWallet(balanceSat: 500000);
      when(() => loadSources.watchFinished(selectedWallet.key))
          .thenAnswer((_) => const Stream.empty());
      when(() => feeEstimates.estimate(any()))
          .thenAnswer((_) async => Ok(_sweepFeeOptions));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(selectedWallet).copyWith(
          wallets: [automaticWallet, selectedWallet],
          isWalletManuallySelected: true,
        ),
      );

      await cubit.continueOnAddressConfirmed();

      expect(cubit.state.selectedBitcoinWallet, selectedWallet);
      expect(cubit.state.isWalletManuallySelected, isTrue);
      expect(cubit.state.step, SendStep.amount);
      verifyNever(
        () => bestWalletUsecase.execute(
          wallets: any(named: 'wallets'),
          request: any(named: 'request'),
          amountSat: any(named: 'amountSat'),
        ),
      );
    });

    test('refreshes the remainder after switching Bitcoin wallets', () async {
      final firstWallet = _bitcoinLocalWallet();
      final secondWallet = _bitcoinWallet(balanceSat: 500000);
      final previewStarted = Completer<void>();
      when(() => coins.load(walletId: secondWallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(() => loadSources.watchFinished(secondWallet.key))
          .thenAnswer((_) => const Stream.empty());
      when(
        () => previewBitcoinFeeUsecase.execute(
          walletId: secondWallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: const [],
          selectedOnly: false,
        ),
      ).thenAnswer((_) async {
        previewStarted.complete();
        return const BitcoinFeePreviewSlot(
          feeSat: 1000,
          unsignedPsbt: 'second-wallet-preview',
          txSize: 140,
          recipientAmountsSat: [10000, 489000],
          isToSelf: false,
        );
      });
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(firstWallet).copyWith(
          wallets: [firstWallet, secondWallet],
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qfirst',
              amount: '10000',
              receivesRemainder: false,
              isValid: true,
            ),
            (
              id: 1,
              address: 'bc1qsecond',
              amount: '',
              receivesRemainder: true,
              isValid: true,
            ),
          ],
          recipientAmountsSat: const [10000, 989000],
        ),
      );

      final switching = cubit.updateSelectedWallet(secondWallet);
      await pumpEventQueue();
      expect(cubit.state.recipientAmountsSat, isEmpty);
      await switching;
      await previewStarted.future;
      await pumpEventQueue();

      expect(cubit.state.recipientAmountsSat, [10000, 489000]);
    });

    test('switches wallets before waiting for the old sync to stop', () async {
      final firstWallet = _bitcoinLocalWallet();
      final secondWallet = _bitcoinWallet(balanceSat: 500000);
      final cancelRequested = Completer<void>();
      final allowCancel = Completer<void>();
      final firstWalletSyncs =
          StreamController<Result<SendSource?, SendFailure>>(
            onCancel: () {
              cancelRequested.complete();
              return allowCancel.future;
            },
          );
      addTearDown(firstWalletSyncs.close);
      when(() => loadSources.watchFinished(firstWallet.key))
          .thenAnswer((_) => firstWalletSyncs.stream);
      when(() => loadSources.watchFinished(secondWallet.key))
          .thenAnswer((_) => const Stream.empty());
      when(() => coins.load(walletId: secondWallet.id))
          .thenAnswer((_) async => Ok(const []));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(readyState(firstWallet));
      await cubit.updateSelectedWallet(firstWallet);
      cubit.setStateForTest(
        cubit.state.copyWith(
          unsignedPsbt: 'old-unsigned',
          signedBitcoinPsbt: 'old-signed',
          buildingTransaction: true,
        ),
      );

      final switching = cubit.updateSelectedWallet(secondWallet);
      await cancelRequested.future;

      expect(cubit.state.selectedBitcoinWallet, secondWallet);
      expect(cubit.state.unsignedPsbt, isNull);
      expect(cubit.state.signedBitcoinPsbt, isNull);
      expect(cubit.state.buildingTransaction, isFalse);

      allowCancel.complete();
      await switching;
    });

    test('discards a transaction build when the wallet changes', () async {
      final firstWallet = _bitcoinLocalWallet();
      final secondWallet = _bitcoinWallet(balanceSat: 500000);
      final prepareStarted = Completer<void>();
      final prepared = Completer<Result<PreparedBitcoinSend, SendFailure>>();
      when(() => coins.load(walletId: firstWallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(() => coins.load(walletId: secondWallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(() => loadSources.watchFinished(secondWallet.key))
          .thenAnswer((_) => const Stream.empty());
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: firstWallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: const [],
          selectedOnly: false,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer((_) {
        prepareStarted.complete();
        return prepared.future;
      });
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(readyState(firstWallet));

      final building = cubit.createTransaction();
      await prepareStarted.future;
      await cubit.updateSelectedWallet(secondWallet);
      prepared.complete(
        Ok((
          unsignedPsbt: 'old-wallet-psbt',
          txSize: 140,
          recipientAmountsSat: [Sats.fromInt(10000), Sats.fromInt(20000)],
          isToSelf: false,
        )),
      );

      expect(await building, isFalse);
      expect(cubit.state.selectedBitcoinWallet, secondWallet);
      expect(cubit.state.unsignedPsbt, isNull);
      expect(cubit.state.signedBitcoinPsbt, isNull);
    });

    test(
      'shows the built MAX amount while preserving its fixed fallback',
      () async {
        final wallet = _bitcoinLocalWallet();
        when(() => coins.load(walletId: wallet.id))
            .thenAnswer((_) async => Ok(const []));
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: const [],
            selectedOnly: false,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenAnswer(
          (_) async => Ok((
            unsignedPsbt: 'unsigned-remainder',
            txSize: 110,
            recipientAmountsSat: [Sats.fromInt(999000)],
            isToSelf: false,
          )),
        );
        when(
          () => calculateBitcoinAbsoluteFeesUsecase.execute(
            psbt: any(named: 'psbt'),
          ),
        ).thenAnswer((_) async => 1000);
        when(
          () => signBitcoinTxUsecase.execute(
            psbt: 'unsigned-remainder',
            walletId: wallet.id,
          ),
        ).thenAnswer((_) async => (signedPsbt: 'signed', txSize: 110));
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(wallet).copyWith(
            amount: '10000',
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '10000',
                receivesRemainder: true,
                isValid: true,
              ),
            ],
          ),
        );

        await cubit.createTransaction();

        expect(cubit.state.amount, '999000');
        expect(cubit.state.confirmedAmountSat, 999000);
        cubit.setRemainderRecipient(0, false);
        expect(
          cubit.state.bitcoinTransactionRecipients.single.amountSat,
          Sats.fromInt(10000),
        );
      },
    );

    test('previews the remainder after a fixed amount changes', () async {
      final wallet = _bitcoinLocalWallet();
      final preview = Completer<BitcoinFeePreviewSlot>();
      late List<BitcoinTransactionRecipient> previewedRecipients;
      when(
        () => previewBitcoinFeeUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: const [],
          selectedOnly: false,
        ),
      ).thenAnswer((invocation) {
        previewedRecipients =
            invocation.namedArguments[#recipients]
                as List<BitcoinTransactionRecipient>;
        return preview.future;
      });
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(wallet).copyWith(
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qfirst',
              amount: '10000',
              receivesRemainder: false,
              isValid: true,
            ),
            (
              id: 1,
              address: 'bc1qsecond',
              amount: '',
              receivesRemainder: true,
              isValid: true,
            ),
          ],
        ),
      );

      await cubit.recipientAmountChanged(0, '12000');
      await untilCalled(
        () => previewBitcoinFeeUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: const [],
          selectedOnly: false,
        ),
      );
      expect(previewedRecipients.map((recipient) => recipient.amountSat), [
        Sats.fromInt(12000),
        null,
      ]);
      preview.complete(
        const BitcoinFeePreviewSlot(
          feeSat: 1000,
          unsignedPsbt: 'preview',
          txSize: 140,
          recipientAmountsSat: [12000, 987000],
          isToSelf: false,
        ),
      );
      await pumpEventQueue();

      expect(cubit.state.recipientAmountsSat, [12000, 987000]);
      expect(cubit.state.bitcoinAbsoluteFeesSat, 1000);
    });

    test(
      'previews fees for multiple fixed recipients with no remainder',
      () async {
        final wallet = _bitcoinLocalWallet();
        final preview = Completer<BitcoinFeePreviewSlot>();
        late List<BitcoinTransactionRecipient> previewedRecipients;
        when(
          () => previewBitcoinFeeUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: const [],
            selectedOnly: false,
          ),
        ).thenAnswer((invocation) {
          previewedRecipients =
              invocation.namedArguments[#recipients]
                  as List<BitcoinTransactionRecipient>;
          return preview.future;
        });
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(wallet).copyWith(
            recipientDrafts: const [
              (
                id: 0,
                address: 'bc1qfirst',
                amount: '10000',
                receivesRemainder: false,
                isValid: true,
              ),
              (
                id: 1,
                address: 'bc1qsecond',
                amount: '20000',
                receivesRemainder: false,
                isValid: true,
              ),
            ],
          ),
        );

        await cubit.recipientAmountChanged(0, '12000');
        await untilCalled(
          () => previewBitcoinFeeUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: const [],
            selectedOnly: false,
          ),
        ).timeout(const Duration(seconds: 2));
        expect(previewedRecipients.map((recipient) => recipient.amountSat), [
          Sats.fromInt(12000),
          Sats.fromInt(20000),
        ]);
        preview.complete(
          const BitcoinFeePreviewSlot(
            feeSat: 1000,
            unsignedPsbt: 'preview',
            txSize: 140,
            recipientAmountsSat: [12000, 20000],
            isToSelf: false,
          ),
        );
        await pumpEventQueue();

        expect(cubit.state.recipientAmountsSat, [12000, 20000]);
        expect(cubit.state.bitcoinAbsoluteFeesSat, 1000);
      },
    );

    test('ignores a slower remainder preview after a newer edit', () async {
      final wallet = _bitcoinLocalWallet();
      final previews = <Completer<BitcoinFeePreviewSlot>>[];
      final firstStarted = Completer<void>();
      final secondStarted = Completer<void>();
      when(
        () => previewBitcoinFeeUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: const [],
          selectedOnly: false,
        ),
      ).thenAnswer((_) {
        final preview = Completer<BitcoinFeePreviewSlot>();
        previews.add(preview);
        if (previews.length == 1) firstStarted.complete();
        if (previews.length == 2) secondStarted.complete();
        return preview.future;
      });
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(wallet).copyWith(
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qfirst',
              amount: '10000',
              receivesRemainder: false,
              isValid: true,
            ),
            (
              id: 1,
              address: 'bc1qsecond',
              amount: '',
              receivesRemainder: true,
              isValid: true,
            ),
          ],
        ),
      );

      await cubit.recipientAmountChanged(0, '11000');
      await firstStarted.future;
      await cubit.recipientAmountChanged(0, '12000');
      await secondStarted.future;

      previews[1].complete(
        const BitcoinFeePreviewSlot(
          feeSat: 1200,
          unsignedPsbt: 'new-preview',
          txSize: 140,
          recipientAmountsSat: [12000, 986800],
          isToSelf: false,
        ),
      );
      await pumpEventQueue();
      previews[0].complete(
        const BitcoinFeePreviewSlot(
          feeSat: 1100,
          unsignedPsbt: 'old-preview',
          txSize: 140,
          recipientAmountsSat: [11000, 987900],
          isToSelf: false,
        ),
      );
      await pumpEventQueue();

      expect(cubit.state.recipientAmountsSat, [12000, 986800]);
      expect(cubit.state.bitcoinAbsoluteFeesSat, 1200);
    });

    test(
      'keeps the newest transaction when fee builds finish out of order',
      () async {
        final wallet = _bitcoinLocalWallet();
        final builds = <Completer<Result<PreparedBitcoinSend, SendFailure>>>[];
        final firstStarted = Completer<void>();
        final secondStarted = Completer<void>();
        when(() => coins.load(walletId: wallet.id))
            .thenAnswer((_) async => Ok(const []));
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: false,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenAnswer((_) {
          final build = Completer<Result<PreparedBitcoinSend, SendFailure>>();
          builds.add(build);
          if (builds.length == 1) firstStarted.complete();
          if (builds.length == 2) secondStarted.complete();
          return build.future;
        });
        when(
          () => calculateBitcoinAbsoluteFeesUsecase.execute(
            psbt: any(named: 'psbt'),
          ),
        ).thenAnswer((_) async => 1000);
        when(
          () => signBitcoinTxUsecase.execute(
            psbt: any(named: 'psbt'),
            walletId: wallet.id,
          ),
        ).thenAnswer(
          (invocation) async => (
            signedPsbt: 'signed-${invocation.namedArguments[#psbt]}',
            txSize: 140,
          ),
        );
        final cubit = buildCubit();
        addTearDown(cubit.close);
        // A fee change rebuilds only while the payment is being confirmed.
        cubit.setStateForTest(
          readyState(wallet).copyWith(step: SendStep.confirm),
        );

        final olderSelection = cubit.feeOptionSelected(FeeSelection.economic);
        await firstStarted.future;
        final newerSelection = cubit.feeOptionSelected(FeeSelection.slow);
        await secondStarted.future;
        builds[1].complete(
          Ok((
            unsignedPsbt: 'newer',
            txSize: 140,
            recipientAmountsSat: [Sats.fromInt(10000), Sats.fromInt(20000)],
            isToSelf: false,
          )),
        );
        await newerSelection;
        builds[0].complete(
          Ok((
            unsignedPsbt: 'older',
            txSize: 140,
            recipientAmountsSat: [Sats.fromInt(10000), Sats.fromInt(20000)],
            isToSelf: false,
          )),
        );
        await olderSelection;

        expect(cubit.state.selectedFeeOption, FeeSelection.slow);
        expect(cubit.state.unsignedPsbt, 'newer');
        expect(cubit.state.signedBitcoinPsbt, 'signed-newer');
      },
    );

    test(
      'a fee change on the amount step refreshes the recipient preview',
      () async {
        final wallet = _bitcoinLocalWallet();
        when(
          () => previewBitcoinFeeUsecase.execute(
            walletId: any(named: 'walletId'),
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: any(named: 'replaceByFee'),
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: any(named: 'selectedOnly'),
          ),
        ).thenAnswer(
          (_) async => const BitcoinFeePreviewSlot(
            feeSat: 300,
            txSize: 200,
            unsignedPsbt: 'preview',
            recipientAmountsSat: [10000, 20000],
          ),
        );
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(wallet).copyWith(step: SendStep.amount),
        );

        await cubit.feeOptionSelected(FeeSelection.slow);
        await Future<void>.delayed(const Duration(milliseconds: 400));

        // The shown fee and amounts follow the new fee; nothing is built.
        verify(
          () => previewBitcoinFeeUsecase.execute(
            walletId: any(named: 'walletId'),
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: any(named: 'replaceByFee'),
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: any(named: 'selectedOnly'),
          ),
        ).called(greaterThanOrEqualTo(1));
        expect(cubit.state.unsignedPsbt, isNull);
      },
    );

    test(
      'does not broadcast an earlier transaction after a rebuild fails',
      () async {
        final wallet = _bitcoinLocalWallet();
        when(() => coins.load(walletId: wallet.id))
            .thenAnswer((_) async => Ok(const []));
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: false,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenThrow(InsufficientFundsException('remainder is dust'));
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(wallet).copyWith(
            step: SendStep.confirm,
            unsignedPsbt: 'old-unsigned',
            signedBitcoinPsbt: 'old-signed',
            recipientAmountsSat: const [10000, 20000],
          ),
        );

        await cubit.feeOptionSelected(FeeSelection.economic);

        expect(cubit.state.unsignedPsbt, isNull);
        expect(cubit.state.signedBitcoinPsbt, isNull);
        expect(cubit.state.recipientAmountsSat, isEmpty);
        expect(cubit.state.confirmedAmountSat, isNull);
        expect(cubit.state.failure, isA<SendInsufficientFundsForFeesFailure>());
        expect(cubit.state.disableConfirmSend, isTrue);

        await cubit.onConfirmTransactionClicked();

        expect(cubit.state.step, SendStep.confirm);
        expect(cubit.state.signedBitcoinPsbt, isNull);
        verifyNever(
          () => broadcastBitcoinTxUsecase.execute(
            any(),
            isPsbt: any(named: 'isPsbt'),
            network: any(named: 'network'),
          ),
        );
      },
    );

    test(
      'invalidates a prepared transaction when wallet UTXOs change',
      () async {
        final wallet = _bitcoinLocalWallet();
        final oldUtxo = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'old',
          sats: 50000,
        );
        final newUtxo = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'new',
          sats: 60000,
        );
        when(() => coins.load(walletId: wallet.id))
            .thenAnswer((_) async => Ok([newUtxo]));
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: false,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenThrow(InsufficientFundsException('remainder is unavailable'));
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(wallet).copyWith(
            step: SendStep.confirm,
            utxos: [oldUtxo],
            unsignedPsbt: 'old-unsigned',
            signedBitcoinPsbt: 'old-signed',
            recipientAmountsSat: const [10000, 39000],
          ),
        );

        await cubit.loadUtxos();

        expect(cubit.state.unsignedPsbt, isNull);
        expect(cubit.state.signedBitcoinPsbt, isNull);
        expect(cubit.state.recipientAmountsSat, isEmpty);

        await cubit.onConfirmTransactionClicked();

        expect(cubit.state.step, SendStep.confirm);
        verifyNever(
          () => broadcastBitcoinTxUsecase.execute(
            any(),
            isPsbt: any(named: 'isPsbt'),
            network: any(named: 'network'),
          ),
        );
      },
    );

    test(
      'rebuilds a watch-only transaction when wallet UTXOs change',
      () async {
        final wallet = _bitcoinWatchOnlyWallet();
        final oldUtxo = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'old',
          sats: 50000,
        );
        final newUtxo = walletUtxoFixture(
          walletId: wallet.id,
          txId: 'new',
          sats: 60000,
        );
        when(() => coins.load(walletId: wallet.id))
            .thenAnswer((_) async => Ok([newUtxo]));
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            replaceByFee: true,
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: false,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenAnswer(
          (_) async => Ok((
            unsignedPsbt: 'fresh-unsigned',
            txSize: 140,
            isToSelf: false,
            recipientAmountsSat: [Sats.fromInt(10000), Sats.fromInt(49900)],
          )),
        );
        when(
          () => calculateBitcoinAbsoluteFeesUsecase.execute(
            psbt: 'fresh-unsigned',
          ),
        ).thenAnswer((_) async => 100);
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          readyState(wallet).copyWith(
            step: SendStep.confirm,
            utxos: [oldUtxo],
            unsignedPsbt: 'old-unsigned',
            recipientAmountsSat: const [10000, 39900],
          ),
        );

        await cubit.loadUtxos();

        expect(cubit.state.unsignedPsbt, 'fresh-unsigned');
        expect(cubit.state.signedBitcoinPsbt, isNull);
        expect(cubit.state.recipientAmountsSat, [10000, 49900]);
        verifyNever(
          () => signBitcoinTxUsecase.execute(
            psbt: any(named: 'psbt'),
            walletId: any(named: 'walletId'),
          ),
        );
      },
    );

    test('keeps the newest same-wallet UTXO refresh', () async {
      final wallet = _bitcoinLocalWallet();
      final selected = walletUtxoFixture(
        walletId: wallet.id,
        txId: 'selected',
        sats: 50000,
      );
      final staleLoad = Completer<List<WalletUtxo>>();
      final latestLoad = Completer<List<WalletUtxo>>();
      var loadCount = 0;
      when(() => coins.load(walletId: wallet.id)).thenAnswer(
        _coinAnswer(
          (_) => loadCount++ == 0 ? staleLoad.future : latestLoad.future,
        ),
      );
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        readyState(wallet).copyWith(
          step: SendStep.amount,
          sweepOutpoints: const {(txId: 'selected', vout: 0)},
          utxos: [selected],
          selectedUtxos: [selected],
        ),
      );

      final staleRefresh = cubit.loadUtxos();
      final latestRefresh = cubit.loadUtxos();
      latestLoad.complete(const []);
      await latestRefresh;
      staleLoad.complete([selected]);
      await staleRefresh;

      expect(cubit.state.utxos, isEmpty);
      expect(cubit.state.selectedUtxos, isEmpty);
      expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
    });

    test('does not confirm a transaction canceled while building', () async {
      final wallet = _bitcoinWatchOnlyWallet();
      final buildStarted = Completer<void>();
      final build = Completer<Result<PreparedBitcoinSend, SendFailure>>();
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: false,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer((_) {
        buildStarted.complete();
        return build.future;
      });
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(readyState(wallet).copyWith(step: SendStep.amount));

      final confirming = cubit.onAmountConfirmed();
      await buildStarted.future;
      cubit.backClicked();
      build.complete(
        Ok((
          unsignedPsbt: 'canceled',
          txSize: 140,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(10000), Sats.fromInt(20000)],
        )),
      );
      await confirming;

      expect(cubit.state.step, SendStep.address);
      expect(cubit.state.unsignedPsbt, isNull);
      expect(cubit.state.amountConfirmedClicked, isFalse);
      verifyNever(
        () => signBitcoinTxUsecase.execute(
          psbt: any(named: 'psbt'),
          walletId: any(named: 'walletId'),
        ),
      );
    });

    test('local signing keeps all prepared recipient amounts', () async {
      final wallet = _bitcoinLocalWallet();
      stubMultiRecipientBuild(wallet);
      when(
        () =>
            signBitcoinTxUsecase.execute(psbt: 'unsigned', walletId: wallet.id),
      ).thenAnswer((_) async => (signedPsbt: 'signed', txSize: 140));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(readyState(wallet));

      await cubit.createTransaction();

      final recipients =
          verify(
                () => prepareBitcoinSendUsecase.execute(
                  walletId: wallet.id,
                  recipients: captureAny(named: 'recipients'),
                  networkFee: any(named: 'networkFee'),
                  replaceByFee: true,
                  selectedInputs: any(named: 'selectedInputs'),
                  selectedOnly: false,
                  hasFrozenInputs: any(named: 'hasFrozenInputs'),
                ),
              ).captured.single
              as List<BitcoinTransactionRecipient>;
      expect(recipients.map((recipient) => recipient.amountSat), [
        Sats.fromInt(10000),
        Sats.fromInt(20000),
      ]);
      expect(cubit.state.recipientAmountsSat, [10000, 20000]);
      expect(cubit.state.signedBitcoinPsbt, 'signed');
    });

    for (final entry in [
      (name: 'watch-only', wallet: _bitcoinWatchOnlyWallet()),
      (name: 'hardware', wallet: _bitcoinHardwareWallet()),
    ]) {
      test(
        '${entry.name} preparation keeps all recipient amounts unsigned',
        () async {
          stubMultiRecipientBuild(entry.wallet);
          final cubit = buildCubit();
          addTearDown(cubit.close);
          cubit.setStateForTest(readyState(entry.wallet));

          await cubit.createTransaction();

          final recipients =
              verify(
                    () => prepareBitcoinSendUsecase.execute(
                      walletId: entry.wallet.id,
                      recipients: captureAny(named: 'recipients'),
                      networkFee: any(named: 'networkFee'),
                      replaceByFee: true,
                      selectedInputs: any(named: 'selectedInputs'),
                      selectedOnly: false,
                      hasFrozenInputs: any(named: 'hasFrozenInputs'),
                    ),
                  ).captured.single
                  as List<BitcoinTransactionRecipient>;
          expect(recipients.map((recipient) => recipient.amountSat), [
            Sats.fromInt(10000),
            Sats.fromInt(20000),
          ]);
          expect(cubit.state.recipientAmountsSat, [10000, 20000]);
          expect(cubit.state.unsignedPsbt, 'unsigned');
          expect(cubit.state.signedBitcoinPsbt, isNull);
          verifyNever(
            () => signBitcoinTxUsecase.execute(
              psbt: any(named: 'psbt'),
              walletId: any(named: 'walletId'),
            ),
          );
        },
      );
    }

    test('never starts a chain swap for multiple recipients', () async {
      final liquidWallet = _liquidWallet(balanceSat: 1000000);
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(readyState(liquidWallet));

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
      expect(cubit.state.chainSwap, isNull);
      verifyNever(
        () => createSendCrossChainSwapUsecase.execute(
          walletId: any(named: 'walletId'),
          destinationAddress: any(named: 'destinationAddress'),
          destinationIsTestnet: any(named: 'destinationIsTestnet'),
          amountSat: any(named: 'amountSat'),
          isInAmountFixed: any(named: 'isInAmountFixed'),
          quotedCounterpartAmountSat: any(named: 'quotedCounterpartAmountSat'),
          note: any(named: 'note'),
        ),
      );
      verifyNever(
        () => prepareLiquidSendUsecase.execute(
          walletId: any(named: 'walletId'),
          address: any(named: 'address'),
          feeRate: any(named: 'feeRate'),
          amountSat: any(named: 'amountSat'),
          drain: any(named: 'drain'),
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      );
    });

    for (final invalidDrafts in [
      const [
        (
          id: 0,
          address: 'bc1qfirst',
          amount: '10000',
          receivesRemainder: false,
          isValid: true,
        ),
        (
          id: 1,
          address: 'invalid',
          amount: '20000',
          receivesRemainder: false,
          isValid: false,
        ),
      ],
      const [
        (
          id: 0,
          address: 'bc1qfirst',
          amount: '0',
          receivesRemainder: false,
          isValid: true,
        ),
        (
          id: 1,
          address: 'bc1qsecond',
          amount: '20000',
          receivesRemainder: false,
          isValid: true,
        ),
      ],
    ]) {
      test(
        'rejects an invalid multi-recipient draft before building',
        () async {
          final cubit = buildCubit();
          addTearDown(cubit.close);
          cubit.setStateForTest(
            readyState(_bitcoinLocalWallet())
                .copyWith(recipientDrafts: invalidDrafts),
          );

          await cubit.onAmountConfirmed();

          expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
          verifyNever(
            () => prepareBitcoinSendUsecase.execute(
              walletId: any(named: 'walletId'),
              recipients: any(named: 'recipients'),
              networkFee: any(named: 'networkFee'),
              replaceByFee: any(named: 'replaceByFee'),
              selectedInputs: any(named: 'selectedInputs'),
              selectedOnly: any(named: 'selectedOnly'),
              hasFrozenInputs: any(named: 'hasFrozenInputs'),
            ),
          );
        },
      );
    }

    test('reports an aggregate multi-recipient shortfall', () async {
      final wallet = _bitcoinLocalWallet();
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: false,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenThrow(InsufficientFundsException('outputs exceed wallet balance'));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(readyState(wallet));

      await cubit.createTransaction();

      expect(cubit.state.failure, isA<SendInsufficientFundsForFeesFailure>());
      expect(cubit.state.step, SendStep.address);
      expect(cubit.state.unsignedPsbt, isNull);
      final recipients =
          verify(
                () => prepareBitcoinSendUsecase.execute(
                  walletId: wallet.id,
                  recipients: captureAny(named: 'recipients'),
                  networkFee: any(named: 'networkFee'),
                  replaceByFee: true,
                  selectedInputs: any(named: 'selectedInputs'),
                  selectedOnly: false,
                  hasFrozenInputs: any(named: 'hasFrozenInputs'),
                ),
              ).captured.single
              as List<BitcoinTransactionRecipient>;
      expect(recipients.map((recipient) => recipient.address), [
        'bc1qfirst',
        'bc1qsecond',
      ]);
      expect(recipients.map((recipient) => recipient.amountSat), [
        Sats.fromInt(10000),
        Sats.fromInt(20000),
      ]);
    });
  });

  test(
    'fixed BIP21 confirms the requested amount from the chosen wallet',
    () async {
      final first = _bitcoinLocalWallet();
      final second = _bitcoinWallet(balanceSat: 1000000);
      final wallets = [first, second];
      final request = _payjoinBip21();
      stubSweepLoad(wallet: first, utxos: []);
      stubSweepLoad(wallet: second, utxos: []);
      when(
        () => bestWalletUsecase.execute(
          wallets: wallets,
          request: request,
          amountSat: 50000,
        ),
      ).thenReturn(Ok(first));
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: second.id,
          recipients: any(
            named: 'recipients',
            that: _paysTo(request.address, amountSat: 50000),
          ),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: false,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer(
        (_) async => Ok((
          unsignedPsbt: 'chosen-wallet-unsigned',
          txSize: 110,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(50000)],
        )),
      );
      when(
        () => calculateBitcoinAbsoluteFeesUsecase.execute(
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async => 100);
      when(
        () => signBitcoinTxUsecase.execute(
          psbt: 'chosen-wallet-unsigned',
          walletId: second.id,
        ),
      ).thenAnswer(
        (_) async => (signedPsbt: 'chosen-wallet-signed', txSize: 110),
      );
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          wallets: wallets,
          paymentRequest: request,
          inputAmountCurrencyCode: 'sats',
        ),
      );

      await cubit.continueOnAddressConfirmed();
      expect(cubit.state.step, SendStep.amount);
      await cubit.amountChanged(amount: '1');
      expect(cubit.state.amount, isEmpty);
      expect(cubit.state.effectiveAmountSat, 50000);
      await cubit.updateSelectedWallet(second);
      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isNull);
      expect(cubit.state.step, SendStep.confirm);
      expect(cubit.state.selectedWallet?.id, second.id);
      expect(cubit.state.confirmedAmountSat, 50000);
      expect(cubit.state.paymentRequest, request);
      verify(
        () => signBitcoinTxUsecase.execute(
          psbt: 'chosen-wallet-unsigned',
          walletId: second.id,
        ),
      ).called(1);
    },
  );

  test(
    'two direct hardware wallets offer a choice even without a local signer',
    () async {
      final first = _bitcoinLocalWallet(signer: WalletSigner.remote);
      final second = _bitcoinWallet(
        balanceSat: 1000000,
        signer: WalletSigner.remote,
      );
      final wallets = [first, second];
      final request = _payjoinBip21();
      stubSweepLoad(wallet: first, utxos: []);
      stubSweepLoad(wallet: second, utxos: []);
      when(
        () => bestWalletUsecase.execute(
          wallets: wallets,
          request: request,
          amountSat: 50000,
        ),
      ).thenReturn(
        const Err(SendInsufficientBalanceFailure('no local signer')),
      );
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          wallets: wallets,
          paymentRequest: request,
          inputAmountCurrencyCode: 'sats',
        ),
      );

      await cubit.continueOnAddressConfirmed();

      expect(cubit.state.failure, isNull);
      expect(cubit.state.step, SendStep.amount);
      expect(
        wallets.map((wallet) => wallet.id),
        contains(cubit.state.selectedWallet?.id),
      );
      expect(cubit.state.effectiveAmountSat, 50000);
      expect(cubit.state.unsignedPsbt, isNull);
      verifyNever(
        () => signBitcoinTxUsecase.execute(
          psbt: any(named: 'psbt'),
          walletId: any(named: 'walletId'),
        ),
      );
    },
  );

  test(
    'fixed BIP21 amount waits for a choice between direct wallets',
    () async {
      final wallet = _bitcoinLocalWallet();
      final secondWallet = _bitcoinWallet(balanceSat: 1000000);
      final wallets = [wallet, secondWallet];
      final request = _payjoinBip21();
      stubSweepLoad(wallet: wallet, utxos: []);
      when(
        () => bestWalletUsecase.execute(
          wallets: wallets,
          request: request,
          amountSat: 50000,
        ),
      ).thenReturn(Ok(wallet));
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: false,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenAnswer(
        (_) async => Ok((
          unsignedPsbt: 'unsigned',
          txSize: 110,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(50000)],
        )),
      );
      when(
        () => calculateBitcoinAbsoluteFeesUsecase.execute(
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async => 100);
      when(
        () =>
            signBitcoinTxUsecase.execute(psbt: 'unsigned', walletId: wallet.id),
      ).thenAnswer((_) async => (signedPsbt: 'signed', txSize: 110));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          wallets: wallets,
          paymentRequest: request,
          inputAmountCurrencyCode: 'sats',
        ),
      );

      await cubit.continueOnAddressConfirmed();

      expect(cubit.state.failure, isNull);
      expect(cubit.state.step, SendStep.amount);
      expect(cubit.state.effectiveAmountSat, 50000);
      expect(cubit.state.paymentRequest, request);
      expect(cubit.state.unsignedPsbt, isNull);
      verifyNever(
        () => prepareBitcoinSendUsecase.execute(
          walletId: wallet.id,
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          replaceByFee: true,
          selectedInputs: any(named: 'selectedInputs'),
          selectedOnly: false,
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      );
    },
  );

  group('SendCubit direct non-Bitcoin requests', () {
    test('routes a zero-amount Lightning invoice to amount entry', () async {
      final wallet = _bitcoinLocalWallet();
      final request = PaymentRequest.bolt11(
        invoice: 'lnbc1invoice',
        amountSat: 0,
        paymentHash: 'hash',
        expiresAt: DateTime(2030).millisecondsSinceEpoch ~/ 1000,
        isTestnet: false,
      );
      when(
        () => bestWalletUsecase.execute(
          wallets: [wallet],
          request: request,
          amountSat: 0,
        ),
      ).thenReturn(Ok(wallet));
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(() => loadSources.watchFinished(wallet.key))
          .thenAnswer((_) => const Stream.empty());
      when(() => feeEstimates.estimate(any()))
          .thenAnswer((_) async => Ok(_sweepFeeOptions));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          wallets: [wallet],
          paymentRequest: request,
          recipientDrafts: const [
            (
              id: 0,
              address: 'lnbc1invoice',
              amount: '',
              receivesRemainder: false,
              isValid: false,
            ),
          ],
        ),
      );

      await cubit.continueOnAddressConfirmed();

      expect(cubit.state.failure, isNull);
      expect(cubit.state.sendType, SendType.lightning);
      expect(cubit.state.step, SendStep.amount);
    });

    test(
      'lets the user choose the source of an invoice two wallets can pay',
      () async {
        final bitcoin = _bitcoinLocalWallet();
        final liquid = _liquidWallet(balanceSat: 1000000);
        final request = PaymentRequest.bolt11(
          invoice: 'lnbc1invoice',
          amountSat: 50000,
          paymentHash: 'hash',
          expiresAt: DateTime(2030).millisecondsSinceEpoch ~/ 1000,
          isTestnet: false,
        );
        when(
          () => bestWalletUsecase.execute(
            wallets: [bitcoin, liquid],
            request: request,
            amountSat: 50000,
          ),
        ).thenReturn(Ok(liquid));
        when(() => coins.load(walletId: liquid.id))
            .thenAnswer((_) async => Ok(const []));
        when(() => loadSources.watchFinished(liquid.key))
            .thenAnswer((_) => const Stream.empty());
        when(() => consolidation.isRequired(any()))
            .thenAnswer((_) async => const Ok(false));
        when(() => feeEstimates.estimate(any()))
            .thenAnswer((_) async => Ok(_sweepFeeOptions));
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          SendState(wallets: [bitcoin, liquid], paymentRequest: request),
        );

        await cubit.continueOnAddressConfirmed();

        expect(cubit.state.failure, isNull);
        expect(cubit.state.sendType, SendType.lightning);
        expect(cubit.state.step, SendStep.amount);
        expect(cubit.state.selectedBitcoinWallet, liquid);
        expect(cubit.state.hasFixedRequestAmount, isTrue);
        // Boltz holds one swap per invoice, so none may exist before the
        // user has confirmed the source.
        verifyNever(
          () => getSendSwapQuoteUsecase.execute(
            wallet: any(named: 'wallet'),
            amountSat: any(named: 'amountSat'),
          ),
        );
        verifyNever(
          () => createSendSwapUsecase.execute(
            walletId: any(named: 'walletId'),
            invoice: any(named: 'invoice'),
            amountSat: any(named: 'amountSat'),
            quote: any(named: 'quote'),
            note: any(named: 'note'),
          ),
        );

        final quote = _MockOrderSwapQuote();
        final order = _MockOrderSwapRecord();
        when(() => quote.inAmountSat).thenReturn(BigInt.from(50100));
        when(() => order.localId).thenReturn('order-from-bitcoin');
        when(() => order.localPayinTransactionId).thenReturn(null);
        when(() => order.localStatus)
            .thenReturn(OrderSwapLocalStatus.payoutInProgress);
        when(() => order.order).thenReturn(null);
        when(() => coins.load(walletId: bitcoin.id))
            .thenAnswer((_) async => Ok(const []));
        when(() => loadSources.watchFinished(bitcoin.key))
            .thenAnswer((_) => const Stream.empty());
        when(
          () => getSendSwapQuoteUsecase.execute(
            wallet: bitcoin,
            amountSat: BigInt.from(50000),
          ),
        ).thenAnswer((_) async => Ok(quote));
        when(
          () => createSendSwapUsecase.execute(
            walletId: bitcoin.id,
            invoice: request as Bolt11PaymentRequest,
            amountSat: 50000,
            quote: quote,
            note: '',
          ),
        ).thenAnswer((_) async => Ok(order));
        when(() => watchSendSwapUsecase.execute('order-from-bitcoin'))
            .thenAnswer((_) => const Stream.empty());

        await cubit.updateSelectedWallet(bitcoin);
        await cubit.onAmountConfirmed();

        expect(cubit.state.failure, isNull);
        expect(cubit.state.lightningOrder, order);
      },
    );

    test('routes a Liquid address to amount entry', () async {
      final wallet = _liquidWallet(balanceSat: 1000000);
      const request = PaymentRequest.liquid(
        address: 'lq1address',
        isTestnet: false,
      );
      when(
        () => bestWalletUsecase.execute(
          wallets: [wallet],
          request: request,
          amountSat: null,
        ),
      ).thenReturn(Ok(wallet));
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok(const []));
      when(() => consolidation.isRequired(wallet.id))
          .thenAnswer((_) async => const Ok(false));
      when(() => loadSources.watchFinished(wallet.key))
          .thenAnswer((_) => const Stream.empty());
      when(() => feeEstimates.estimate(any()))
          .thenAnswer((_) async => Ok(_sweepFeeOptions));
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          wallets: [wallet],
          paymentRequest: request,
          recipientDrafts: const [
            (
              id: 0,
              address: 'lq1address',
              amount: '',
              receivesRemainder: false,
              isValid: false,
            ),
          ],
        ),
      );

      await cubit.continueOnAddressConfirmed();

      expect(cubit.state.failure, isNull);
      expect(cubit.state.sendType, SendType.liquid);
      expect(cubit.state.step, SendStep.amount);
    });
  });

  group('SendCubit._watchPayjoin', () {
    for (final (cause, failure, settleImmediately) in [
      (
        'unknown publication',
        const SendTransactionConfirmationFailure(
          keptPayjoinOriginalTxId: 'sender-orig-txid',
          payjoinPublicationUnknown: true,
        ),
        false,
      ),
      (
        'proven non-delivery of its original',
        const SendTransactionConfirmationFailure(
          keptPayjoinOriginalTxId: 'sender-orig-txid',
        ),
        true,
      ),
      (
        'a duplicate refusal',
        const SendTransactionConfirmationFailure(
          logMessage: 'A Payjoin session already exists for this payment',
        ),
        false,
      ),
    ]) {
      test('adopts the canonical session after $cause', () async {
        final cubit = buildCubit(
          adoptPayjoinSender: GetAdoptablePayjoinSenderUsecase(payjoinSessions),
        );
        addTearDown(cubit.close);
        final sender = _sender(
          status: PayjoinStatus.requested,
          uri: _canonicalSenderUri,
        );
        when(
          () => payjoinSessions.senderByRequestUri(
            network: BitcoinNetwork.mainnet,
            requestUri: _payjoinBip21().uri,
          ),
        ).thenAnswer((_) async => Ok(sender));
        when(
          () => sendWithPayjoinUsecase.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            bip21: _payjoinBip21().uri,
            prepared: any(named: 'prepared'),
            amountSat: any(named: 'amountSat'),
            networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          ),
        ).thenAnswer((_) async => Err(failure));
        cubit.setStateForTest(
          payjoinReadyState().copyWith(
            signedBitcoinPsbt: 'signed-regular-psbt',
          ),
        );

        await cubit.onConfirmTransactionClicked();

        expect(cubit.state.step, SendStep.sending);
        expect(cubit.state.payjoinSender, sender);
        verify(
          () => watchPayjoinUsecase.execute(
            ids: [_canonicalSenderUri],
            network: BitcoinNetwork.mainnet,
          ),
        ).called(1);
        if (settleImmediately) {
          verify(
            () => broadcastPayjoinOriginalUsecase.execute(_canonicalSenderUri),
          ).called(1);
          verifyNoMoreInteractions(broadcastPayjoinOriginalUsecase);
        } else {
          verifyNever(() => broadcastPayjoinOriginalUsecase.execute(any()));
        }
        verifyNever(
          () => broadcastBitcoinTxUsecase.execute(
            any(),
            isPsbt: any(named: 'isPsbt'),
            network: any(named: 'network'),
          ),
        );
      });
    }

    for (final (label, lookup) in [
      (
        'no row is found',
        const Ok<PayjoinSenderSession?, PayjoinFailure>(null),
      ),
      (
        'the lookup fails',
        const Err<PayjoinSenderSession?, PayjoinFailure>(
          PayjoinStorageFailure('session lookup failed'),
        ),
      ),
    ]) {
      test(
        'keeps confirm disabled when publication is unknown and $label',
        () async {
          final cubit = buildCubit(
            adoptPayjoinSender: GetAdoptablePayjoinSenderUsecase(
              payjoinSessions,
            ),
          );
          addTearDown(cubit.close);
          when(
            () => payjoinSessions.senderByRequestUri(
              network: BitcoinNetwork.mainnet,
              requestUri: _payjoinBip21().uri,
            ),
          ).thenAnswer((_) async => lookup);
          when(
            () => sendWithPayjoinUsecase.execute(
              walletId: any(named: 'walletId'),
              network: any(named: 'network'),
              bip21: any(named: 'bip21'),
              prepared: any(named: 'prepared'),
              amountSat: any(named: 'amountSat'),
              networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
            ),
          ).thenAnswer(
            (_) async => const Err(
              SendTransactionConfirmationFailure(
                keptPayjoinOriginalTxId: 'sender-orig-txid',
                payjoinPublicationUnknown: true,
              ),
            ),
          );
          cubit.setStateForTest(
            payjoinReadyState().copyWith(
              signedBitcoinPsbt: 'signed-regular-psbt',
            ),
          );

          await cubit.onConfirmTransactionClicked();

          expect(cubit.state.step, SendStep.confirm);
          expect(cubit.state.payjoinSender, isNull);
          expect(cubit.state.disableConfirmSend, isTrue);
          cubit.clearFailure();
          await cubit.onConfirmTransactionClicked();
          expect(cubit.state.disableConfirmSend, isTrue);
          verify(
            () => sendWithPayjoinUsecase.execute(
              walletId: any(named: 'walletId'),
              network: any(named: 'network'),
              bip21: any(named: 'bip21'),
              prepared: any(named: 'prepared'),
              amountSat: any(named: 'amountSat'),
              networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
            ),
          ).called(1);
          verifyNever(() => broadcastPayjoinOriginalUsecase.execute(any()));
          verifyNever(
            () => broadcastBitcoinTxUsecase.execute(
              any(),
              isPsbt: any(named: 'isPsbt'),
              network: any(named: 'network'),
            ),
          );
          final quote = _MockOrderSwapQuote();
          final quoteWallet = _bitcoinLocalWallet();
          final quoteAmount = BigInt.from(50000);
          when(
            () => getSendSwapQuoteUsecase.execute(
              wallet: quoteWallet,
              amountSat: quoteAmount,
            ),
          ).thenAnswer((_) async => Ok(quote));

          expect(
            await cubit.loadSendSwapQuote(
              wallet: quoteWallet,
              amountSat: quoteAmount,
            ),
            isTrue,
          );

          expect(cubit.state.lightningQuote, same(quote));
          expect(cubit.state.failure, isNull);
          expect(cubit.state.hasUnknownPayjoinPublication, isTrue);
          expect(cubit.state.disableConfirmSend, isTrue);
          cubit.backClicked();
          expect(cubit.state.step, SendStep.confirm);
        },
      );
    }

    test(
      'drops a second proposal retry while the first is in flight',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        final paused = _sender(
          status: PayjoinStatus.proposed,
          spendFailure: const PayjoinSpendBlockedFailure(),
        );
        cubit.setStateForTest(cubit.state.copyWith(payjoinSender: paused));
        final pending = Completer<Result<PayjoinSession, SendFailure>>();
        when(() => retryPayjoinProposalUsecase.execute(paused.id))
            .thenAnswer((_) => pending.future);
        final first = cubit.retryPayjoinProposal();
        final second = cubit.retryPayjoinProposal();
        verify(() => retryPayjoinProposalUsecase.execute(paused.id)).called(1);
        pending.complete(const Err(SendSpendBlockedFailure()));
        await Future.wait([first, second]);
        expect(cubit.state.failure, isA<SendSpendBlockedFailure>());
        await cubit.retryPayjoinProposal();
        verify(() => retryPayjoinProposalUsecase.execute(paused.id)).called(1);
      },
    );

    test('proposal retry discards a result for a replaced session', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final paused = _sender(
        status: PayjoinStatus.proposed,
        spendFailure: const PayjoinSpendBlockedFailure(),
      );
      cubit.setStateForTest(cubit.state.copyWith(payjoinSender: paused));
      final pending = Completer<Result<PayjoinSession, SendFailure>>();
      when(() => retryPayjoinProposalUsecase.execute(paused.id))
          .thenAnswer((_) => pending.future);
      final retry = cubit.retryPayjoinProposal();
      cubit.setStateForTest(cubit.state.copyWith(payjoinSender: null));
      pending.complete(const Err(SendSpendBlockedFailure()));
      await retry;
      expect(cubit.state.failure, isNull);
      expect(cubit.state.payjoinSender, isNull);
    });

    test('proposal retry releases its guard after an exception', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final paused = _sender(
        status: PayjoinStatus.proposed,
        spendFailure: const PayjoinSpendBlockedFailure(),
      );
      cubit.setStateForTest(cubit.state.copyWith(payjoinSender: paused));
      when(() => retryPayjoinProposalUsecase.execute(paused.id))
          .thenThrow(Exception('retry failed'));
      await expectLater(cubit.retryPayjoinProposal(), throwsException);
      when(() => retryPayjoinProposalUsecase.execute(paused.id))
          .thenAnswer((_) async => Ok(paused));
      await cubit.retryPayjoinProposal();
      verify(() => retryPayjoinProposalUsecase.execute(paused.id)).called(2);
    });

    for (final terminal in [
      PayjoinStatus.completed,
      PayjoinStatus.aborted,
      PayjoinStatus.expired,
    ]) {
      test('late proposal retry does not overwrite $terminal', () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        final paused = _sender(
          status: PayjoinStatus.proposed,
          spendFailure: const PayjoinSpendBlockedFailure(),
        );
        cubit.setStateForTest(cubit.state.copyWith(payjoinSender: paused));
        final pending = Completer<Result<PayjoinSession, SendFailure>>();
        when(() => retryPayjoinProposalUsecase.execute(paused.id))
            .thenAnswer((_) => pending.future);
        final retry = cubit.retryPayjoinProposal();
        cubit.setStateForTest(
          cubit.state.copyWith(payjoinSender: _sender(status: terminal)),
        );
        pending.complete(const Err(SendSpendBlockedFailure()));
        await retry;
        expect(cubit.state.failure, isNull);
        expect(cubit.state.payjoinSender?.status, terminal);
      });
    }

    test('paused proposal keeps payment context and surfaces typed refusal until completion', () async {
      final cubit = await armWatcher(buildCubit());
      addTearDown(cubit.close);
      final previousStep = cubit.state.step;
      final previousTxId = cubit.state.txId;
      payjoinEvents.add(
        _sender(
          status: PayjoinStatus.proposed,
          spendFailure: const PayjoinSpendBlockedFailure(),
        ),
      );
      await pumpEventQueue();
      expect(cubit.state.step, previousStep);
      expect(cubit.state.txId, previousTxId);
      expect(cubit.state.failure, isA<SendPayjoinPausedFailure>());
      expect(cubit.state.payjoinSender?.canRetryProposal, isTrue);
      payjoinEvents.add(
        _sender(status: PayjoinStatus.completed, txId: 'accepted-proposal'),
      );
      await pumpEventQueue();
      expect(cubit.state.step, SendStep.success);
      expect(cubit.state.failure, isNull);
      expect(cubit.state.txId, 'accepted-proposal');
    });

    test(
      'confirm starts payjoin even when the regular PSBT was pre-signed',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        when(
          () => sendWithPayjoinUsecase.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            bip21: any(named: 'bip21'),
            prepared: any(named: 'prepared'),
            amountSat: any(named: 'amountSat'),
            networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          ),
        ).thenAnswer(
          (_) async => Ok<PayjoinSenderSession, SendFailure>(
            _sender(status: PayjoinStatus.requested),
          ),
        );
        cubit.setStateForTest(
          payjoinReadyState().copyWith(
            signedBitcoinPsbt: 'signed-regular-psbt',
          ),
        );

        await cubit.onConfirmTransactionClicked();

        expect(cubit.state.step, SendStep.sending);
        expect(cubit.state.payjoinSender?.status, PayjoinStatus.requested);
        verify(
          () => sendWithPayjoinUsecase.execute(
            walletId: 'w1',
            network: BitcoinNetwork.mainnet,
            bip21: any(named: 'bip21'),
            prepared: any(
              named: 'prepared',
              that: isA<PreparedBitcoinSpend>().having(
                (value) => value.unsignedPsbt,
                'reviewed PSBT',
                'cHNidP8=',
              ),
            ),
            amountSat: 50000,
            networkFeesSatPerVb: 2,
          ),
        ).called(1);
        verifyNever(
          () => broadcastBitcoinTxUsecase.execute(
            walletId: any(named: 'walletId'),
            any(),
            isPsbt: any(named: 'isPsbt'),
            network: BitcoinNetwork.mainnet,
          ),
        );
      },
    );

    // The payjoin-only path skips createTransaction(), so nothing else clears
    // a failure left by the previous attempt and every retry gets trapped.
    test(
      'a failed payjoin start can be retried from the confirm screen',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        var attempts = 0;
        when(
          () => sendWithPayjoinUsecase.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            bip21: any(named: 'bip21'),
            prepared: any(named: 'prepared'),
            amountSat: any(named: 'amountSat'),
            networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          ),
        ).thenAnswer((_) async {
          attempts++;
          if (attempts == 1) {
            return const Err<PayjoinSenderSession, SendFailure>(
              SendTransactionConfirmationFailure(
                logMessage: 'payjoin directory unreachable',
              ),
            );
          }
          return Ok<PayjoinSenderSession, SendFailure>(
            _sender(status: PayjoinStatus.requested),
          );
        });
        cubit.setStateForTest(
          payjoinReadyState().copyWith(
            signedBitcoinPsbt: 'signed-regular-psbt',
          ),
        );

        await cubit.onConfirmTransactionClicked();
        expect(cubit.state.step, SendStep.confirm);
        expect(cubit.state.failure, isA<SendTransactionConfirmationFailure>());

        await cubit.onConfirmTransactionClicked();

        expect(attempts, 2);
        expect(cubit.state.step, SendStep.sending);
        expect(cubit.state.payjoinSender?.status, PayjoinStatus.requested);
        verifyNever(() => broadcastPayjoinOriginalUsecase.execute(any()));
      },
    );

    // The engine persists the session, signed original included, before the
    // directory POST and keeps it when the POST fails; at expiry it broadcasts
    // that original. Re-arming Confirm would let a rebuilt send pay the same
    // payee again on other coins.
    test('a failed payjoin start that left a saved session adopts it instead '
        'of re-arming Confirm', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(
        () => sendWithPayjoinUsecase.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          bip21: any(named: 'bip21'),
          prepared: any(named: 'prepared'),
          amountSat: any(named: 'amountSat'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        ),
      ).thenAnswer(
        (_) async => const Err<PayjoinSenderSession, SendFailure>(
          SendTransactionConfirmationFailure(
            logMessage: 'payjoin directory unreachable',
            keptPayjoinOriginalTxId: 'sender-orig-txid',
          ),
        ),
      );
      when(
        () => getAdoptablePayjoinSenderUsecase.execute(
          network: BitcoinNetwork.mainnet,
          requestUri: _payjoinBip21().uri,
          walletId: 'w1',
          amountSat: 50000,
          expectedOriginalTxId: 'sender-orig-txid',
        ),
      ).thenAnswer((_) async => _sender(status: PayjoinStatus.requested));
      cubit.setStateForTest(
        payjoinReadyState().copyWith(signedBitcoinPsbt: 'signed-regular-psbt'),
      );

      await cubit.onConfirmTransactionClicked();

      expect(cubit.state.step, SendStep.sending);
      expect(cubit.state.failure, isNull);
      expect(cubit.state.payjoinSender?.status, PayjoinStatus.requested);
      expect(cubit.state.txId, 'sender-orig-txid');
      verifyNever(
        () => broadcastBitcoinTxUsecase.execute(
          any(),
          isPsbt: any(named: 'isPsbt'),
          network: any(named: 'network'),
        ),
      );
      // The stored row cannot pick up a proposal: the engine is asked to
      // settle it with the original now instead of at the session deadline.
      verify(() => broadcastPayjoinOriginalUsecase.execute(_payjoinBip21().uri))
          .called(1);
    });

    test('a kept session whose stored row carries another original is not '
        'adopted', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(
        () => sendWithPayjoinUsecase.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          bip21: any(named: 'bip21'),
          prepared: any(named: 'prepared'),
          amountSat: any(named: 'amountSat'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        ),
      ).thenAnswer(
        (_) async => const Err<PayjoinSenderSession, SendFailure>(
          SendTransactionConfirmationFailure(
            logMessage: 'payjoin directory unreachable',
            keptPayjoinOriginalTxId: 'other-original',
          ),
        ),
      );
      when(
        () => getAdoptablePayjoinSenderUsecase.execute(
          network: BitcoinNetwork.mainnet,
          requestUri: _payjoinBip21().uri,
          walletId: 'w1',
          amountSat: 50000,
          expectedOriginalTxId: 'other-original',
        ),
      ).thenAnswer((_) async => null);
      cubit.setStateForTest(
        payjoinReadyState().copyWith(signedBitcoinPsbt: 'signed-regular-psbt'),
      );

      await cubit.onConfirmTransactionClicked();

      expect(cubit.state.payjoinSender, isNull);
      expect(cubit.state.failure, isA<SendTransactionConfirmationFailure>());
      verifyNever(
        () => broadcastPayjoinOriginalUsecase.execute(_payjoinBip21().uri),
      );
    });

    test('a kept session settled by the immediate fallback resolves the send '
        'without waiting for the session stream', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(
        () => sendWithPayjoinUsecase.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          bip21: any(named: 'bip21'),
          prepared: any(named: 'prepared'),
          amountSat: any(named: 'amountSat'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        ),
      ).thenAnswer(
        (_) async => const Err<PayjoinSenderSession, SendFailure>(
          SendTransactionConfirmationFailure(
            logMessage: 'payjoin directory unreachable',
            keptPayjoinOriginalTxId: 'sender-orig-txid',
          ),
        ),
      );
      when(
        () => getAdoptablePayjoinSenderUsecase.execute(
          network: BitcoinNetwork.mainnet,
          requestUri: _payjoinBip21().uri,
          walletId: 'w1',
          amountSat: 50000,
          expectedOriginalTxId: 'sender-orig-txid',
        ),
      ).thenAnswer((_) async => _sender(status: PayjoinStatus.requested));
      // The stream published the settlement before the watch attached: the
      // broadcast's own return value is the only copy the cubit sees.
      when(() => broadcastPayjoinOriginalUsecase.execute(_payjoinBip21().uri))
          .thenAnswer((_) async => _sender(status: PayjoinStatus.aborted));
      cubit.setStateForTest(
        payjoinReadyState().copyWith(
          signedBitcoinPsbt: 'signed-regular-psbt',
          label: 'coffee',
        ),
      );

      await cubit.onConfirmTransactionClicked();
      await pumpEventQueue();

      expect(cubit.state.step, SendStep.success);
      expect(cubit.state.txId, 'sender-orig-txid');
      expect(cubit.state.payjoinSender?.status, PayjoinStatus.aborted);
      verify(() => loadSources.read('w1', sync: true)).called(1);
      final stored =
          verify(() => labelsFacade.store(captureAny())).captured.single
              as NewLabel;
      expect(stored.reference, 'sender-orig-txid');
      expect(stored.label, 'coffee');
    });

    test('a failed payjoin start adopts a saved session that already holds '
        'a proposal', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(
        () => sendWithPayjoinUsecase.execute(
          walletId: any(named: 'walletId'),
          network: any(named: 'network'),
          bip21: any(named: 'bip21'),
          prepared: any(named: 'prepared'),
          amountSat: any(named: 'amountSat'),
          networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
        ),
      ).thenAnswer(
        (_) async => const Err<PayjoinSenderSession, SendFailure>(
          SendTransactionConfirmationFailure(
            logMessage: 'A Payjoin session already exists for this payment',
          ),
        ),
      );
      when(
        () => getAdoptablePayjoinSenderUsecase.execute(
          network: BitcoinNetwork.mainnet,
          requestUri: _payjoinBip21().uri,
          walletId: 'w1',
          amountSat: 50000,
          expectedOriginalTxId: null,
        ),
      ).thenAnswer((_) async => _sender(status: PayjoinStatus.proposed));
      cubit.setStateForTest(
        payjoinReadyState().copyWith(signedBitcoinPsbt: 'signed-regular-psbt'),
      );

      await cubit.onConfirmTransactionClicked();

      expect(cubit.state.step, SendStep.sending);
      expect(cubit.state.payjoinSender?.status, PayjoinStatus.proposed);
      // The rejection came from the duplicate guard, not from a failed post:
      // the live negotiation is watched, never downgraded to the original.
      verifyNever(
        () => broadcastPayjoinOriginalUsecase.execute(_payjoinBip21().uri),
      );
    });

    test(
      'an adopted session that is paused shows the paused failure',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        when(
          () => sendWithPayjoinUsecase.execute(
            walletId: any(named: 'walletId'),
            network: any(named: 'network'),
            bip21: any(named: 'bip21'),
            prepared: any(named: 'prepared'),
            amountSat: any(named: 'amountSat'),
            networkFeesSatPerVb: any(named: 'networkFeesSatPerVb'),
          ),
        ).thenAnswer(
          (_) async => const Err<PayjoinSenderSession, SendFailure>(
            SendTransactionConfirmationFailure(
              logMessage: 'A Payjoin session already exists for this payment',
            ),
          ),
        );
        when(
          () => getAdoptablePayjoinSenderUsecase.execute(
            network: BitcoinNetwork.mainnet,
            requestUri: _payjoinBip21().uri,
            walletId: 'w1',
            amountSat: 50000,
          ),
        ).thenAnswer(
          (_) async => _sender(
            status: PayjoinStatus.proposed,
            spendFailure: const PayjoinSpendBlockedFailure(),
          ),
        );
        cubit.setStateForTest(
          payjoinReadyState().copyWith(
            signedBitcoinPsbt: 'signed-regular-psbt',
          ),
        );

        await cubit.onConfirmTransactionClicked();

        expect(cubit.state.step, SendStep.sending);
        expect(cubit.state.failure, isA<SendPayjoinPausedFailure>());
        expect(cubit.state.payjoinSender?.canRetryProposal, isTrue);
      },
    );

    test('a completed PayjoinSender (real payjoin, txId set) resolves the flow '
        'to success with the payjoin txid, syncs the wallet and stores the '
        'user label on that final txid', () async {
      final cubit = await armWatcher(buildCubit(), label: 'coffee');
      addTearDown(cubit.close);

      // signTransaction set state.txId = originalTxId provisionally.
      expect(cubit.state.txId, 'sender-orig-txid');
      expect(cubit.state.step, SendStep.confirm);

      payjoinEvents.add(
        _sender(status: PayjoinStatus.completed, txId: 'real-payjoin-txid'),
      );
      await pumpEventQueue();

      expect(cubit.state.step, SendStep.success);
      expect(cubit.state.txId, 'real-payjoin-txid');
      // The wallet is synced (sync: true) once the payjoin resolves.
      verify(() => loadSources.read('w1', sync: true)).called(1);
      // The typed label is persisted on the FINAL (payjoin) txid.
      final stored =
          verify(() => labelsFacade.store(captureAny())).captured.single
              as NewLabel;
      expect(stored.reference, 'real-payjoin-txid');
      expect(stored.label, 'coffee');
    });

    test('an aborted PayjoinSender (fallback broadcast, txId null) resolves to '
        'success with the ORIGINAL txid', () async {
      final cubit = await armWatcher(buildCubit());
      addTearDown(cubit.close);

      payjoinEvents.add(_sender(status: PayjoinStatus.aborted));
      await pumpEventQueue();

      expect(cubit.state.step, SendStep.success);
      expect(cubit.state.txId, 'sender-orig-txid');
    });

    test('an expired PayjoinSender whose transaction is already visible '
        'settles on it instead of returning to confirm', () async {
      final cubit = await armWatcher(buildCubit(), label: 'coffee');
      addTearDown(cubit.close);
      when(
        () => getVisiblePayjoinTransactionUsecase.execute(_payjoinBip21().uri),
      ).thenAnswer((_) async => 'sender-orig-txid');

      payjoinEvents.add(_sender(status: PayjoinStatus.expired));
      await pumpEventQueue();

      // The receiver, or a fallback the sync had not caught up with, paid
      // the payee: offering Confirm again would pay a second time.
      expect(cubit.state.step, SendStep.success);
      expect(cubit.state.txId, 'sender-orig-txid');
      expect(cubit.state.failure, isNull);
      verify(() => loadSources.read('w1', sync: true)).called(1);
      final stored =
          verify(() => labelsFacade.store(captureAny())).captured.single
              as NewLabel;
      expect(stored.reference, 'sender-orig-txid');
    });

    test('an expired PayjoinSender returns to confirm with a broadcast-failure '
        'exception AND clears both txId and payjoinSender so a retry starts '
        'clean (C7 regression pin)', () async {
      final cubit = await armWatcher(buildCubit());
      addTearDown(cubit.close);

      // The provisional txId + payjoinSender are set before the event.
      expect(cubit.state.txId, 'sender-orig-txid');
      expect(cubit.state.payjoinSender, isNotNull);

      payjoinEvents.add(_sender(status: PayjoinStatus.expired));
      await pumpEventQueue();

      expect(cubit.state.step, SendStep.confirm);
      expect(cubit.state.failure, isA<SendTransactionConfirmationFailure>());
      expect(
        (cubit.state.failure! as SendTransactionConfirmationFailure)
            .isBroadcastFailure,
        isTrue,
      );
      // The key C7 clear: both must be nulled so broadcastTransaction's
      // `txId != null` guard no longer short-circuits the retry.
      expect(cubit.state.txId, isNull);
      expect(cubit.state.payjoinSender, isNull);
    });

    test(
      'a non-terminal event (requested/proposed) only updates payjoinSender; '
      'the step stays put (not success, not confirm-with-failure)',
      () async {
        final cubit = await armWatcher(buildCubit());
        addTearDown(cubit.close);

        final stepBefore = cubit.state.step;

        payjoinEvents.add(_sender(status: PayjoinStatus.proposed));
        await pumpEventQueue();

        expect(cubit.state.payjoinSender, isNotNull);
        expect(cubit.state.payjoinSender!.status, PayjoinStatus.proposed);
        expect(cubit.state.step, stepBefore);
        expect(cubit.state.step, isNot(SendStep.success));
        expect(cubit.state.failure, isNull);
      },
    );
  });

  group('SendCubit — hardware-signer transaction verification', () {
    SendState hardwareSignReadyState() => SendState(
      step: SendStep.confirm,
      sendType: SendType.bitcoin,
      selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
      unsignedPsbt: 'cHNidP8=',
      confirmedAmountSat: 50000,
    );

    test('a signed transaction that fails verification is refused and never '
        'stored for broadcast', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(hardwareSignReadyState());
      when(
        () => verifySignedTxUsecase.execute(
          unsignedPsbt: any(named: 'unsignedPsbt'),
          signedTransaction: any(named: 'signedTransaction'),
        ),
      ).thenAnswer(
        (_) async => const Err<void, SendFailure>(
          SendTransactionConfirmationFailure(
            logMessage: 'The signed transaction does not match',
          ),
        ),
      );

      await cubit.updateSignedBitcoinTx(
        'deadbeef',
        prepared:
            cubit.preparedBitcoin ??
            SpendFixtures.preparedBitcoin(unsignedPsbt: '', fee: Sats.zero),
      );

      expect(
        cubit.state.signedBitcoinTx,
        isNull,
        reason: 'a tampered transaction must never reach the broadcast path',
      );
      expect(cubit.state.failure, isA<SendTransactionConfirmationFailure>());
    });

    test('a signed transaction passing the output check is stored', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(hardwareSignReadyState());

      await cubit.updateSignedBitcoinTx(
        'deadbeef',
        prepared:
            cubit.preparedBitcoin ??
            SpendFixtures.preparedBitcoin(unsignedPsbt: '', fee: Sats.zero),
      );

      expect(cubit.state.signedBitcoinTx, 'deadbeef');
      expect(cubit.state.failure, isNull);
      verify(
        () => verifySignedTxUsecase.execute(
          unsignedPsbt: 'cHNidP8=',
          signedTransaction: 'deadbeef',
        ),
      ).called(1);
    });

    test('a valid retry clears the previous verification error', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(hardwareSignReadyState());
      var attempts = 0;
      when(
        () => verifySignedTxUsecase.execute(
          unsignedPsbt: any(named: 'unsignedPsbt'),
          signedTransaction: any(named: 'signedTransaction'),
        ),
      ).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) {
          return const Err<void, SendFailure>(
            SendTransactionConfirmationFailure(
              logMessage: 'The signed transaction does not match',
            ),
          );
        }
        return const Ok<void, SendFailure>(null);
      });

      expect(
        await cubit.updateSignedBitcoinTx(
          'tampered',
          prepared:
              cubit.preparedBitcoin ??
              SpendFixtures.preparedBitcoin(unsignedPsbt: '', fee: Sats.zero),
        ),
        isFalse,
      );
      expect(cubit.state.failure, isA<SendTransactionConfirmationFailure>());

      expect(
        await cubit.updateSignedBitcoinTx(
          'valid',
          prepared:
              cubit.preparedBitcoin ??
              SpendFixtures.preparedBitcoin(unsignedPsbt: '', fee: Sats.zero),
        ),
        isTrue,
      );
      expect(cubit.state.signedBitcoinTx, 'valid');
      expect(cubit.state.failure, isNull);
    });

    test(
      'a signed transaction with no unsigned PSBT in state is refused',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          hardwareSignReadyState().copyWith(unsignedPsbt: null),
        );

        expect(
          await cubit.updateSignedBitcoinTx(
            'deadbeef',
            prepared: SpendFixtures.preparedBitcoin(
              unsignedPsbt: '',
              fee: Sats.zero,
            ),
          ),
          isFalse,
        );

        expect(cubit.state.signedBitcoinTx, isNull);
        verifyNever(
          () => verifySignedTxUsecase.execute(
            unsignedPsbt: any(named: 'unsignedPsbt'),
            signedTransaction: any(named: 'signedTransaction'),
          ),
        );
      },
    );
  });

  group('SendCubit.onAmountConfirmed note handling', () {
    /// A Lightning send whose invoice carries a description. The description is
    /// the only record of what the payment was for, and the note is what ends
    /// up as a label on the sender's own transaction — so an empty note takes
    /// the description rather than dropping it. A note the user typed always
    /// wins over the description.
    SendState lightningReadyState({String label = ''}) => SendState(
      step: SendStep.confirm,
      sendType: SendType.lightning,
      selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
      paymentRequest: const PaymentRequest.bolt11(
        invoice: 'lnbc1-invoice',
        amountSat: 50000,
        paymentHash: 'hash',
        description: 'Order 123456',
        expiresAt: 0,
        isTestnet: false,
      ),
      label: label,
    );

    /// Stops `onAmountConfirmed` right after the emit under test: the quote
    /// lookup is the next call and returning an error makes it bail out.
    void stubQuoteFailure() {
      when(
        () => getSendSwapQuoteUsecase.execute(
          wallet: any(named: 'wallet'),
          amountSat: any(named: 'amountSat'),
        ),
      ).thenAnswer((_) async => const Err(SendInvoiceExpiredFailure()));
    }

    test('an empty note is seeded with the invoice description', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubQuoteFailure();
      cubit.setStateForTest(lightningReadyState());

      await cubit.onAmountConfirmed();

      expect(cubit.state.lightningInvoice, isNotNull);
      expect(cubit.state.label, 'Order 123456');
    });

    test('a note the user typed overrides the invoice description', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubQuoteFailure();
      cubit.setStateForTest(lightningReadyState(label: 'coffee'));

      await cubit.onAmountConfirmed();

      expect(cubit.state.label, 'coffee');
    });

    test('surfaces a quote failure without creating a swap', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubQuoteFailure();
      cubit.setStateForTest(lightningReadyState());

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isA<SendInvoiceExpiredFailure>());
      expect(cubit.state.creatingSwap, isFalse);
      expect(cubit.state.lightningOrder, isNull);
      verifyNever(
        () => createSendSwapUsecase.execute(
          walletId: 'w1',
          invoice: cubit.state.lightningInvoice!,
          amountSat: 50000,
          quote: null,
          note: 'Order 123456',
        ),
      );
    });
  });

  group('SendCubit.broadcastTransaction - BIP21 advertising pj without an '
      'attempted payjoin', () {
    SendState plainSignedState({String label = ''}) => SendState(
      step: SendStep.sending,
      sendType: SendType.bitcoin,
      selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
      paymentRequest: _payjoinBip21(),
      payjoinGloballyEnabled: false,
      isToSelf: false,
      signedBitcoinPsbt: 'signed-psbt',
      label: label,
    );

    for (final wrapped in [true, false]) {
      test('broadcast failure persists no foreign text wrapped=$wrapped', () async {
        const foreign =
            'tcp://private-electrum.invalid:50001 foreign-rejection';
        final directory = await Directory.systemTemp.createTemp('send-log-');
        final reporter = _BroadcastReporter();
        final console = <String>[];
        final previousPrint = debugPrint;
        debugPrint = (message, {wrapWidth}) {
          if (message != null) console.add(message);
        };
        log = Logger.replace(directory: directory, reporter: reporter);
        addTearDown(() async {
          debugPrint = previousPrint;
          await log.flush();
          log = Logger.replace(directory: Directory.current);
          await directory.delete(recursive: true);
        });
        final cubit = buildCubit();
        addTearDown(cubit.close);
        final error = wrapped
            ? BroadcastTransactionException(foreign)
            : Exception(foreign);
        when(
          () => broadcastBitcoinTxUsecase.execute(
            walletId: 'w1',
            any(),
            isPsbt: any(named: 'isPsbt'),
            network: BitcoinNetwork.mainnet,
          ),
        ).thenAnswer(
          (_) => Future.error(error, StackTrace.fromString(foreign)),
        );
        cubit.setStateForTest(plainSignedState());
        await cubit.broadcastTransaction();
        await log.flush();
        final disk = await log.logsFile.readAsString();
        expect(disk, isNot(contains('private-electrum.invalid')));
        expect(console.join('\n'), isNot(contains('private-electrum.invalid')));
        verifyZeroInteractions(reporter);
        expect(
          disk,
          contains(
            'send_broadcast_failed category=${wrapped ? 'outcomeUnknown' : 'unexpected'}',
          ),
        );
        expect(cubit.state.txId, isNull);
        expect(cubit.state.broadcastingTransaction, isFalse);
        final failure =
            cubit.state.failure as SendTransactionConfirmationFailure;
        expect(failure.isBroadcastFailure, wrapped);
        expect(failure.logMessage, isNot(contains(foreign)));
      });
    }

    test('spend refusal exposes the localized failure without retry', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(
        () => broadcastBitcoinTxUsecase.execute(
          'signed-psbt',
          walletId: 'w1',
          isPsbt: true,
          network: BitcoinNetwork.mainnet,
        ),
      ).thenThrow(
        const WalletSpendBlockedException(BitcoinSpendStatus.pending),
      );
      cubit.setStateForTest(plainSignedState());

      await cubit.broadcastTransaction();

      expect(cubit.state.failure, isA<SendSpendBlockedFailure>());
      expect(cubit.state.broadcastingTransaction, isFalse);
      expect(cubit.state.txId, isNull);
      verify(
        () => broadcastBitcoinTxUsecase.execute(
          'signed-psbt',
          walletId: 'w1',
          isPsbt: true,
          network: BitcoinNetwork.mainnet,
        ),
      ).called(1);
    });

    test('a busy wallet is not reported as awaiting a payment', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(
        () => broadcastBitcoinTxUsecase.execute(
          'signed-psbt',
          walletId: 'w1',
          isPsbt: true,
          network: BitcoinNetwork.mainnet,
        ),
      ).thenThrow(const WalletSpendBlockedException(BitcoinSpendStatus.busy));
      cubit.setStateForTest(plainSignedState());

      await cubit.broadcastTransaction();

      expect(
        cubit.state.failure,
        isA<SendSpendBlockedFailure>().having((f) => f.busy, 'busy', isTrue),
      );
    });

    void stubBroadcast() {
      when(
        () => broadcastBitcoinTxUsecase.execute(
          walletId: 'w1',
          any(),
          isPsbt: any(named: 'isPsbt'),
          network: BitcoinNetwork.mainnet,
        ),
      ).thenAnswer((_) async => 'broadcast-txid');
    }

    test(
      'broadcasts the signed transaction and succeeds with its txid',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        stubBroadcast();
        cubit.setStateForTest(plainSignedState());

        await cubit.broadcastTransaction();

        verify(
          () => broadcastBitcoinTxUsecase.execute(
            walletId: 'w1',
            'signed-psbt',
            isPsbt: true,
            network: BitcoinNetwork.mainnet,
          ),
        ).called(1);
        expect(cubit.state.txId, 'broadcast-txid');
        expect(cubit.state.step, SendStep.success);
        expect(cubit.state.failure, isNull);
      },
    );

    test(
      'post-broadcast refresh failure keeps success and logs no foreign text',
      () async {
        const foreign =
            'tcp://private-electrum.invalid:50001 foreign-rejection';
        final directory = await Directory.systemTemp.createTemp(
          'send-refresh-log-',
        );
        log = Logger.replace(directory: directory);
        addTearDown(() async {
          await log.flush();
          log = Logger.replace(directory: Directory.current);
          await directory.delete(recursive: true);
        });
        final cubit = buildCubit();
        addTearDown(cubit.close);
        stubBroadcast();
        when(() => loadSources.read(any(), sync: true))
            .thenAnswer((_) async => const Err(SendUnexpectedFailure(foreign)));
        cubit.setStateForTest(plainSignedState());
        await cubit.broadcastTransaction();
        await pumpEventQueue();
        await log.flush();
        final disk = await log.logsFile.readAsString();
        expect(disk, isNot(contains('private-electrum.invalid')));
        expect(
          disk,
          contains('send_post_broadcast_refresh_failed category=unexpected'),
        );
        expect(cubit.state.step, SendStep.success);
        expect(cubit.state.txId, 'broadcast-txid');
        expect(cubit.state.failure, isNull);
      },
    );

    test(
      'retries a failed broadcast with the same signed transaction',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          plainSignedState().copyWith(step: SendStep.confirm),
        );
        when(
          () => broadcastBitcoinTxUsecase.execute(
            'signed-psbt',
            isPsbt: true,
            network: BitcoinNetwork.mainnet,
            walletId: 'w1',
          ),
        ).thenThrow(BroadcastTransactionException('connection closed'));

        await cubit.onConfirmTransactionClicked();

        expect(cubit.state.step, SendStep.confirm);
        expect(cubit.state.broadcastingTransaction, isFalse);
        expect(cubit.state.txId, isNull);
        expect(cubit.state.signedBitcoinPsbt, 'signed-psbt');
        expect(
          cubit.state.failure,
          isA<SendTransactionConfirmationFailure>().having(
            (failure) => failure.isBroadcastFailure,
            'broadcast failure',
            isTrue,
          ),
        );
        stubBroadcast();
        when(
          () =>
              watchWalletTransactionByTxIdUsecase.watchWalletTransactionByTxId(
                walletId: 'w1',
                txId: 'broadcast-txid',
              ),
        ).thenAnswer((_) => const Stream.empty());

        await cubit.onConfirmTransactionClicked();

        expect(cubit.state.step, SendStep.success);
        expect(cubit.state.failure, isNull);
        expect(cubit.state.txId, 'broadcast-txid');
        verify(
          () => broadcastBitcoinTxUsecase.execute(
            'signed-psbt',
            isPsbt: true,
            network: BitcoinNetwork.mainnet,
            walletId: 'w1',
          ),
        ).called(2);
      },
    );

    test('with a user label, stores the label on the broadcast txid', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubBroadcast();
      cubit.setStateForTest(plainSignedState(label: 'coffee'));

      await cubit.broadcastTransaction();

      verify(
        () => broadcastBitcoinTxUsecase.execute(
          walletId: 'w1',
          'signed-psbt',
          isPsbt: true,
          network: BitcoinNetwork.mainnet,
        ),
      ).called(1);
      expect(cubit.state.txId, 'broadcast-txid');
      expect(cubit.state.step, SendStep.success);
      expect(cubit.state.failure, isNull);
      final stored =
          verify(() => labelsFacade.store(captureAny())).captured.single
              as NewLabel;
      expect(stored.reference, 'broadcast-txid');
      expect(stored.label, 'coffee');
    });
  });

  SendSource stubPaymentRequestContinuation() {
    final wallet = _bitcoinLocalWallet();
    when(() => coins.load(walletId: wallet.id))
        .thenAnswer((_) async => Ok(const []));
    when(() => loadSources.watchFinished(wallet.key))
        .thenAnswer((_) => const Stream.empty());
    when(() => feeEstimates.estimate(any()))
        .thenAnswer((_) async => Ok(_sweepFeeOptions));
    return wallet;
  }

  test(
    'an unavailable routed account never falls back to another wallet',
    () async {
      final wallet = stubPaymentRequestContinuation();
      final cubit = buildCubit(wallet: wallet);
      addTearDown(cubit.close);
      when(() => loadSources.read(wallet.id))
          .thenAnswer((_) async => const Ok(null));
      when(() => detectBitcoinStringUsecase.execute(data: 'recipient'))
          .thenAnswer(
            (_) async => const PaymentRequest.bitcoin(
              address: 'recipient',
              isTestnet: false,
            ),
          );

      await cubit.onChangedText('recipient');
      await cubit.continueOnAddressConfirmed();

      expect(cubit.state.selectedWallet, isNull);
      expect(cubit.state.step, SendStep.address);
      expect(cubit.state.failure, isA<SendUnexpectedFailure>());
    },
  );

  test('does not broadcast when a selected coin becomes unavailable during validation', () async {
    final cubit = buildCubit();
    addTearDown(cubit.close);
    final selected = _utxo(amountSat: 10000);
    when(
      () => validateBitcoinSelectionUsecase.execute(
        walletId: 'w-bitcoin',
        selectedInputs: {selected.outpoint},
      ),
    ).thenAnswer((_) async => const Err(SendSelectedCoinsUnavailableFailure()));
    cubit.setStateForTest(
      SendState(
        step: SendStep.sending,
        selectedWallet: SendWalletBitcoin(_bitcoinWallet(balanceSat: 20000)),
        selectedUtxos: [selected],
        unsignedPsbt: 'unsigned-psbt',
        signedBitcoinPsbt: 'signed-psbt',
      ),
    );

    await cubit.broadcastTransaction();

    expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
    expect(cubit.state.step, SendStep.confirm);
    expect(cubit.state.unsignedPsbt, isNull);
    expect(cubit.state.signedBitcoinPsbt, isNull);
    verifyNever(
      () => broadcastBitcoinTxUsecase.execute(
        walletId: any(named: 'walletId'),
        any(),
        isPsbt: any(named: 'isPsbt'),
        network: BitcoinNetwork.mainnet,
      ),
    );
  });

  group('SendCubit input currency without a price', () {
    test('keeps the bitcoin unit when the chosen fiat has no price', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          inputAmountCurrencyCode: BitcoinUnit.sats.code,
          fiatCurrencyCode: 'USD',
          fiatCurrencyCodes: const ['USD', 'CAD'],
          exchangeRate: 70000,
        ),
      );
      when(() => send.exchangeRate(currencyCode: 'CAD'))
          .thenAnswer((_) async => const Err(SendPriceUnavailableFailure()));

      await cubit.onCurrencyChanged('CAD');

      expect(cubit.state.inputAmountCurrencyCode, BitcoinUnit.sats.code);
      expect(cubit.state.isInputAmountFiat, isFalse);
    });

    test('a price that does not come leaves no rate, not a zero one', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        const SendState(fiatCurrencyCode: 'USD', exchangeRate: 70000),
      );
      when(() => send.exchangeRate(currencyCode: 'USD'))
          .thenAnswer((_) async => const Err(SendPriceUnavailableFailure()));

      await cubit.getExchangeRate();

      expect(cubit.state.exchangeRate, isNull);
      expect(cubit.state.failure, isNull);
    });

    test('a failure other than no price is shown', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        const SendState(fiatCurrencyCode: 'USD', exchangeRate: 70000),
      );
      when(
        () => send.exchangeRate(currencyCode: 'USD'),
      ).thenAnswer((_) async => const Err(SendUnexpectedFailure('settings')));

      await cubit.getExchangeRate();

      expect(cubit.state.exchangeRate, isNull);
      expect(cubit.state.failure, isA<SendUnexpectedFailure>());
    });
  });

  group('SendCubit payment request input', () {
    test('stores sanitized input while parsing it', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      const parsed = PaymentRequest.lnAddress(address: 'user@example.com');
      when(() => detectBitcoinStringUsecase.execute(data: 'user@example.com'))
          .thenAnswer((_) async => parsed);

      await cubit.onChangedText('  "user@example.com"  ');

      expect(cubit.state.copiedRawPaymentRequest, 'user@example.com');
      expect(cubit.state.paymentRequest, parsed);
      verify(() => detectBitcoinStringUsecase.execute(data: 'user@example.com'))
          .called(1);
    });

    test(
      'reports invalid input after on-change validation completes',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        when(() => detectBitcoinStringUsecase.execute(data: any(named: 'data')))
            .thenThrow(const FormatException('invalid'));

        // The unified field reports the latest validation result while keeping
        // the raw prefix editable.
        for (final prefix in ['b', 'bc', 'bc1', 'bc1q']) {
          await cubit.onChangedText(prefix);
          expect(
            cubit.state.failure,
            isA<SendInvalidPaymentRequestFailure>(),
            reason: 'the completed validation of "$prefix" is invalid',
          );
        }

        await cubit.continueOnAddressConfirmed();

        expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
      },
    );

    test(
      'clears a stale error while a replacement address is validated',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        when(() => detectBitcoinStringUsecase.execute(data: 'nonsense'))
            .thenThrow(const FormatException('invalid'));
        await cubit.onChangedText('nonsense');
        expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());

        final pending = Completer<PaymentRequest>();
        when(() => detectBitcoinStringUsecase.execute(data: 'valid'))
            .thenAnswer((_) => pending.future);
        final editing = cubit.onChangedText('valid');
        expect(cubit.state.failure, isNull);
        pending.complete(
          const PaymentRequest.bitcoin(address: 'valid', isTestnet: false),
        );
        await editing;
        expect(cubit.state.failure, isNull);
        expect(cubit.state.paymentRequestAddress, 'valid');
      },
    );

    test('parses the current input when continuing', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(() => detectBitcoinStringUsecase.execute(data: 'invalid-address'))
          .thenThrow(const FormatException('invalid'));

      cubit.onChangedText('invalid-address');
      await cubit.continueOnAddressConfirmed();

      verify(() => detectBitcoinStringUsecase.execute(data: 'invalid-address'))
          .called(1);
      expect(cubit.state.paymentRequest, isNull);
      expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
      expect(cubit.state.loadingBestWallet, isFalse);
    });

    test('waits for current input parsing before validating', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final parsing = Completer<PaymentRequest>();
      when(() => detectBitcoinStringUsecase.execute(data: 'pending-address'))
          .thenAnswer((_) => parsing.future);

      final input = cubit.onChangedText('pending-address');
      var submitCompleted = false;
      final submit = cubit.continueOnAddressConfirmed().whenComplete(
        () => submitCompleted = true,
      );
      await Future<void>.delayed(Duration.zero);

      try {
        expect(submitCompleted, isFalse);
      } finally {
        parsing.completeError(const FormatException('invalid'));
        await input;
        await submit;
      }
      expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
      expect(cubit.state.loadingBestWallet, isFalse);
    });

    test('treats normalized empty input as clear', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(() => detectBitcoinStringUsecase.execute(data: ''))
          .thenThrow(StateError('empty'));

      await cubit.onChangedText('  ""  ');

      expect(cubit.state.copiedRawPaymentRequest, isEmpty);
      expect(cubit.state.paymentRequest, isNull);
      expect(cubit.state.failure, isNull);
    });

    test(
      'continues with the Lightning alternative from a BIP21 request',
      () async {
        final wallet = _bitcoinLocalWallet();
        const request = PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: 'bitcoin:bc1qfirst?lightning=lnbc1invoice',
          address: 'bc1qfirst',
          lightning: 'lnbc1invoice',
        );
        const invoice = PaymentRequest.bolt11(
          invoice: 'lnbc1invoice',
          amountSat: 0,
          paymentHash: 'hash',
          expiresAt: 2000000000,
          isTestnet: false,
        );
        when(
          () => bestWalletUsecase.execute(
            wallets: [wallet],
            request: invoice,
            amountSat: 0,
          ),
        ).thenReturn(Ok(wallet));
        when(() => coins.load(walletId: wallet.id))
            .thenAnswer((_) async => Ok(const []));
        when(() => loadSources.watchFinished(wallet.key))
            .thenAnswer((_) => const Stream.empty());
        when(() => feeEstimates.estimate(any()))
            .thenAnswer((_) async => Ok(_sweepFeeOptions));
        final cubit = buildCubit(parsePaymentRequest: (_) async => invoice);
        addTearDown(cubit.close);
        cubit.setStateForTest(
          SendState(wallets: [wallet], paymentRequest: request),
        );

        await cubit.continueOnAddressConfirmed();

        expect(cubit.state.paymentRequest, invoice);
        expect(cubit.state.sendType, SendType.lightning);
        expect(cubit.state.step, SendStep.amount);
        expect(cubit.state.loadingBestWallet, isFalse);
      },
    );

    test(
      'does not convert a payment detector StateError into input failure',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        when(() => detectBitcoinStringUsecase.execute(data: 'invalid-address'))
            .thenThrow(StateError('detector state is invalid'));

        await expectLater(
          cubit.onChangedText('invalid-address'),
          throwsStateError,
        );
        await expectLater(cubit.continueOnAddressConfirmed(), throwsStateError);
        await expectLater(
          cubit.scanAndContinue('invalid-address'),
          throwsStateError,
        );
      },
    );

    test('a valid scan fills in the recipient without continuing', () async {
      final cubit = buildCubit(wallet: stubPaymentRequestContinuation());
      addTearDown(cubit.close);
      const request = PaymentRequest.bitcoin(
        address: 'bc1qrecipient',
        isTestnet: false,
      );
      when(() => detectBitcoinStringUsecase.execute(data: 'bc1qrecipient'))
          .thenAnswer((_) async => request);

      await cubit.onScannedPaymentRequest('bc1qrecipient');

      expect(cubit.state.paymentRequest, request);
      expect(cubit.state.step, SendStep.address);
      verifyNever(
        () => bestWalletUsecase.execute(
          wallets: any(named: 'wallets'),
          request: any(named: 'request'),
          amountSat: any(named: 'amountSat'),
        ),
      );
    });

    test('a scanner update clears stale MAX state outside a sweep', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        SendState(
          sendType: SendType.bitcoin,
          sendMax: true,
          recipientDrafts: const [
            (
              id: 0,
              address: 'bc1qold',
              amount: '',
              receivesRemainder: true,
              isValid: true,
            ),
          ],
        ),
      );
      when(() => detectBitcoinStringUsecase.execute(data: 'invalid-address'))
          .thenThrow(const FormatException('invalid'));

      await cubit.scanAndContinue('invalid-address');

      expect(cubit.state.sendMax, isFalse);
      expect(cubit.state.hasRemainderRecipient, isFalse);
    });

    test(
      'keeps a newer valid submit result when an older one completes',
      () async {
        final cubit = buildCubit(wallet: stubPaymentRequestContinuation());
        addTearDown(cubit.close);
        final oldResult = Completer<PaymentRequest>();
        final newResult = Completer<PaymentRequest>();
        when(
          () => detectBitcoinStringUsecase.execute(data: any(named: 'data')),
        ).thenAnswer((invocation) {
          final data = invocation.namedArguments[#data] as String;
          return data == 'old-address' ? oldResult.future : newResult.future;
        });

        cubit.onChangedText('old-address');
        final oldSubmit = cubit.continueOnAddressConfirmed();
        cubit.onChangedText('new-address');
        final newSubmit = cubit.continueOnAddressConfirmed();
        newResult.complete(
          const PaymentRequest.lnAddress(address: 'new@example.com'),
        );
        await newSubmit;
        oldResult.complete(
          const PaymentRequest.bitcoin(address: 'old', isTestnet: true),
        );
        await oldSubmit;

        expect(cubit.state.copiedRawPaymentRequest, 'new-address');
        expect(
          cubit.state.paymentRequest,
          const PaymentRequest.lnAddress(address: 'new@example.com'),
        );
      },
    );

    test(
      'ignores an obsolete recipient result while keeping the current input',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        final oldParsing = Completer<PaymentRequest>();
        final newParsing = Completer<PaymentRequest>();
        when(
          () => detectBitcoinStringUsecase.execute(data: any(named: 'data')),
        ).thenAnswer((invocation) {
          final data = invocation.namedArguments[#data] as String;
          return data == 'old-address' ? oldParsing.future : newParsing.future;
        });
        cubit.setStateForTest(
          const SendState(
            copiedRawPaymentRequest: 'old-address',
            paymentRequest: PaymentRequest.bitcoin(
              address: 'old-address',
              isTestnet: true,
            ),
          ),
        );

        final oldFuture = cubit.onChangedText('old-address');
        final newFuture = cubit.onChangedText('new-address');
        expect(cubit.state.copiedRawPaymentRequest, 'new-address');
        expect(cubit.state.paymentRequest, isNull);

        oldParsing.complete(
          const PaymentRequest.bitcoin(address: 'old', isTestnet: true),
        );
        await oldFuture;
        expect(cubit.state.paymentRequest, isNull);

        newParsing.complete(
          const PaymentRequest.lnAddress(address: 'new@example.com'),
        );
        await newFuture;

        expect(
          cubit.state.paymentRequest,
          const PaymentRequest.lnAddress(address: 'new@example.com'),
        );
        verify(() => detectBitcoinStringUsecase.execute(data: 'old-address'))
            .called(1);
        verify(() => detectBitcoinStringUsecase.execute(data: 'new-address'))
            .called(1);
      },
    );

    test('keeps a newer valid result when an older parse fails', () async {
      final cubit = buildCubit(wallet: stubPaymentRequestContinuation());
      addTearDown(cubit.close);
      final oldResult = Completer<PaymentRequest>();
      final newResult = Completer<PaymentRequest>();
      when(() => detectBitcoinStringUsecase.execute(data: any(named: 'data')))
          .thenAnswer((invocation) {
            final data = invocation.namedArguments[#data] as String;
            return data == 'old-address' ? oldResult.future : newResult.future;
          });

      cubit.onChangedText('old-address');
      final oldSubmit = cubit.continueOnAddressConfirmed();
      cubit.onChangedText('new-address');
      final newSubmit = cubit.continueOnAddressConfirmed();
      newResult.complete(
        const PaymentRequest.lnAddress(address: 'new@example.com'),
      );
      await newSubmit;
      oldResult.completeError(const FormatException('old input is invalid'));
      await oldSubmit;

      expect(
        cubit.state.paymentRequest,
        const PaymentRequest.lnAddress(address: 'new@example.com'),
      );
    });

    test('stops an obsolete continuation resumed after wallet utxos load', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final wallet = _bitcoinWallet(balanceSat: 100000);
      final oldUtxosLoaded = Completer<List<WalletUtxo>>();
      const oldRequest = PaymentRequest.bitcoin(
        address: 'old-address',
        isTestnet: false,
      );
      const newRequest = PaymentRequest.lnAddress(address: 'new@example.com');

      when(
        () => bestWalletUsecase.execute(
          wallets: any(named: 'wallets'),
          request: any(named: 'request'),
          amountSat: any(named: 'amountSat'),
        ),
      ).thenReturn(Ok<SendSource, SendFailure>(wallet));
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok(await oldUtxosLoaded.future));
      when(() => consolidation.isRequired(wallet.id))
          .thenAnswer((_) async => const Ok(false));
      when(() => feeEstimates.estimate(any()))
          .thenAnswer((_) async => Ok(_feeOptions()));
      when(() => loadSources.watchFinished(wallet.key)).thenAnswer(
        (_) => const Stream<Result<SendSource?, SendFailure>>.empty(),
      );

      when(() => detectBitcoinStringUsecase.execute(data: 'old-address'))
          .thenAnswer((_) async => oldRequest);
      final oldContinuation = cubit.scanAndContinue('old-address');
      await untilCalled(() => coins.load(walletId: wallet.id));
      verify(() => coins.load(walletId: wallet.id)).called(1);

      when(() => detectBitcoinStringUsecase.execute(data: 'new@example.com'))
          .thenAnswer((_) async => newRequest);
      final newContinuation = cubit.scanAndContinue('new@example.com');
      await newContinuation;
      expect(cubit.state.sendType, SendType.lightning);

      oldUtxosLoaded.complete(const <WalletUtxo>[]);
      await oldContinuation;

      expect(
        cubit.state.sendType,
        SendType.lightning,
        reason:
            'an obsolete continuation must not overwrite the current send type',
      );
      verify(() => feeEstimates.estimate(any())).called(2);
    });

    test('stops an obsolete continuation resumed after fees load', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final wallet = _bitcoinWallet(balanceSat: 100000);
      final oldBitcoinFeesLoaded = Completer<Result<FeeOptions, FeesFailure>>();
      const oldRequest = PaymentRequest.bitcoin(
        address: 'old-address',
        isTestnet: false,
      );
      const newRequest = PaymentRequest.lnAddress(address: 'new@example.com');

      when(
        () => bestWalletUsecase.execute(
          wallets: any(named: 'wallets'),
          request: any(named: 'request'),
          amountSat: any(named: 'amountSat'),
        ),
      ).thenReturn(Ok<SendSource, SendFailure>(wallet));
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok(const <WalletUtxo>[]));
      when(() => consolidation.isRequired(wallet.id))
          .thenAnswer((_) async => const Ok(false));
      when(() => feeEstimates.estimate(BitcoinNetwork.mainnet))
          .thenAnswer((_) => oldBitcoinFeesLoaded.future);
      when(() => feeEstimates.estimate(LiquidNetwork.mainnet))
          .thenAnswer((_) async => Ok(_feeOptions()));
      when(() => loadSources.watchFinished(wallet.key)).thenAnswer(
        (_) => const Stream<Result<SendSource?, SendFailure>>.empty(),
      );
      when(() => detectBitcoinStringUsecase.execute(data: 'new@example.com'))
          .thenAnswer((_) async => newRequest);

      when(() => detectBitcoinStringUsecase.execute(data: 'old-address'))
          .thenAnswer((_) async => oldRequest);
      final oldContinuation = cubit.scanAndContinue('old-address');
      await untilCalled(() => feeEstimates.estimate(BitcoinNetwork.mainnet));

      await cubit.onChangedText('new@example.com');
      expect(cubit.state.step, SendStep.address);

      oldBitcoinFeesLoaded.complete(Ok(_feeOptions()));
      await oldContinuation;

      expect(cubit.state.paymentRequest, newRequest);
      expect(
        cubit.state.step,
        SendStep.address,
        reason: 'an obsolete continuation must not advance the current input',
      );
    });

    test(
      'loads fixed LNURL limits only after confirming the recipient',
      () async {
        const recipient = 'user@example.com';
        const request = PaymentRequest.lnAddress(address: recipient);
        final cubit = buildCubit(wallet: stubPaymentRequestContinuation());
        addTearDown(cubit.close);

        when(() => detectBitcoinStringUsecase.execute(data: recipient))
            .thenAnswer((_) async => request);
        when(() => lnurlPayLimitsRepository.read(recipient))
            .thenAnswer((_) async => Ok(_lnurlLimits(5000000, 5000000)));

        await cubit.onChangedText(recipient);
        verifyNever(() => lnurlPayLimitsRepository.read(recipient));
        await cubit.continueOnAddressConfirmed();

        expect(cubit.state.step, SendStep.amount);
        expect(cubit.state.hasFixedRequestAmount, isTrue);
        expect(cubit.state.effectiveAmountSat, 5000);
        await cubit.amountChanged(amount: '2000');
        expect(cubit.state.effectiveAmountSat, 5000);
        verify(() => lnurlPayLimitsRepository.read(recipient)).called(1);
      },
    );

    for (final (typed, expected) in [
      ('', 'Wallet of Satoshi: ishi'),
      ('Rent', 'Rent'),
    ]) {
      test(
        'a Lightning address note is "$expected" when the user typed "$typed"',
        () async {
          const recipient = 'ishi@walletofsatoshi.com';
          const request = PaymentRequest.lnAddress(address: recipient);
          final cubit = buildCubit(wallet: stubPaymentRequestContinuation());
          addTearDown(cubit.close);

          when(() => detectBitcoinStringUsecase.execute(data: recipient))
              .thenAnswer((_) async => request);
          when(() => lnurlPayLimitsRepository.read(recipient)).thenAnswer(
            (_) async => Ok(
              _lnurlLimits(
                1000,
                10000000,
                description: 'Wallet of Satoshi: ishi',
              ),
            ),
          );

          await cubit.onChangedText(recipient);
          if (typed.isNotEmpty) cubit.noteChanged(typed);
          await cubit.continueOnAddressConfirmed();

          expect(cubit.state.label, expected);
        },
      );
    }

    test(
      'does not request an invoice for an out-of-range LNURL amount',
      () async {
        const recipient = 'user@example.com';
        final cubit = buildCubit();
        addTearDown(cubit.close);
        cubit.setStateForTest(
          SendState(
            step: SendStep.amount,
            paymentRequest: const PaymentRequest.lnAddress(address: recipient),
            lnurlPay: (
              recipient: recipient,
              limits: _lnurlLimits(5000000, 10000000),
            ),
            amount: '4999',
            inputAmountCurrencyCode: 'sats',
          ),
        );

        await cubit.onAmountConfirmed();

        expect(cubit.state.failure, isA<SendLnurlAmountOutOfBoundsFailure>());
        verifyNever(
          () => resolveLightningAddressUsecase.execute(
            lightningAddress: recipient,
            amountSat: any(named: 'amountSat'),
          ),
        );
      },
    );

    test('ignores old LNURL limits when a new recipient is typed', () async {
      const first = 'first@example.com';
      const second = 'second@example.com';
      final cubit = buildCubit(wallet: stubPaymentRequestContinuation());
      addTearDown(cubit.close);
      final origin = Completer<Result<LnurlPayLimits, SendFailure>>();
      when(
        () => detectBitcoinStringUsecase.execute(data: first),
      ).thenAnswer((_) async => const PaymentRequest.lnAddress(address: first));
      when(() => detectBitcoinStringUsecase.execute(data: second)).thenAnswer(
        (_) async => const PaymentRequest.lnAddress(address: second),
      );
      when(() => lnurlPayLimitsRepository.read(first))
          .thenAnswer((_) => origin.future);
      await cubit.onChangedText(first);
      final initial = cubit.continueOnAddressConfirmed();
      await untilCalled(() => lnurlPayLimitsRepository.read(first));
      await cubit.onChangedText(second);

      origin.complete(Ok(_lnurlLimits(5000000, 5000000)));
      await initial;

      expect(cubit.state.paymentRequestAddress, second);
      expect(cubit.state.lnurlPayLimits, isNull);
      expect(cubit.state.step, SendStep.address);
    });

    test('ignores an invoice response from a canceled LNURL attempt', () async {
      const recipient = 'user@example.com';
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final entry = SendState(
        step: SendStep.amount,
        selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
        paymentRequest: const PaymentRequest.lnAddress(address: recipient),
        lnurlPay: (recipient: recipient, limits: _lnurlLimits(1000, 10000000)),
        amount: '5000',
        inputAmountCurrencyCode: 'sats',
      );
      cubit.setStateForTest(entry);
      final first = Completer<Result<Bolt11PaymentRequest, SendFailure>>();
      final second = Completer<Result<Bolt11PaymentRequest, SendFailure>>();
      var attempt = 0;
      when(
        () => resolveLightningAddressUsecase.execute(
          lightningAddress: recipient,
          amountSat: 5000,
        ),
      ).thenAnswer((_) => (++attempt == 1 ? first : second).future);

      final canceled = cubit.onAmountConfirmed();
      cubit.backClicked();
      cubit.setStateForTest(entry);
      final active = cubit.onAmountConfirmed();
      expect(attempt, 2);

      first.complete(const Err(SendInvoiceExpiredFailure()));
      await canceled;
      expect(cubit.state.failure, isNull);
      expect(cubit.state.amountConfirmedClicked, isTrue);

      second.complete(const Err(SendInvalidPaymentRequestFailure()));
      await active;
      expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
      expect(cubit.state.amountConfirmedClicked, isFalse);
    });

    test('validates scanned raw input before continuing', () async {
      const request = PaymentRequest.lnAddress(address: 'user@example.com');
      final cubit = buildCubit(wallet: stubPaymentRequestContinuation());
      addTearDown(cubit.close);

      // A scanned value uses the same detector as typed or pasted input.
      when(() => detectBitcoinStringUsecase.execute(data: 'user@example.com'))
          .thenAnswer((_) async => request);
      await cubit.scanAndContinue('  user@example.com  ');

      expect(cubit.state.copiedRawPaymentRequest, 'user@example.com');
      expect(cubit.state.paymentRequest, request);
      verify(() => detectBitcoinStringUsecase.execute(data: 'user@example.com'))
          .called(1);
    });
  });

  for (final vanished in [false, true]) {
    test('revision preserves Max coin control; vanished=$vanished', () async {
      final revisions = StreamController<WalletRevisionState>();
      final cubit = buildCubit(
        watchWalletRevisionsUsecase: WatchWalletRevisionsUsecase(
          revisions.stream,
        ),
      );
      addTearDown(cubit.close);
      addTearDown(revisions.close);
      final wallet = _bitcoinWallet(balanceSat: 1000000);
      final selected = _utxo(amountSat: 100000);
      final other = _utxo(amountSat: 900000, vout: 1);
      when(() => loadSources.read(wallet.id))
          .thenAnswer((_) async => Ok(wallet));
      when(() => coins.load(walletId: wallet.id))
          .thenAnswer((_) async => Ok([if (!vanished) selected, other]));
      cubit.setStateForTest(
        SendState(
          selectedWallet: SendWalletBitcoin(wallet),
          utxos: [selected, other],
          selectedUtxos: [selected],
          sendMax: true,
          unsignedPsbt: 'unsigned',
          signedBitcoinPsbt: 'signed',
        ),
      );
      final refreshed = cubit.stream.firstWhere((s) => s.utxos.contains(other));
      revisions.add(
        WalletRevisionState(
          stamp: WalletRevision(
            key: WalletKey(id: wallet.id, network: BitcoinNetwork.mainnet),
            generation: 1,
            revision: 2,
          ),
          lifecycle: WalletLifecycle.active,
        ),
      );
      await refreshed;
      expect(cubit.state.sendMax, isTrue);
      if (vanished) {
        expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
        expect(cubit.state.unsignedPsbt, isNull);
        expect(cubit.state.signedBitcoinPsbt, isNull);
      } else {
        expect(cubit.state.selectedUtxos.map((u) => u.outpoint), [
          selected.outpoint,
        ]);
      }
    });
  }

  group('SendCubit.loadUtxos', () {
    test(
      'drops a missing selected coin and invalidates its transaction',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        final selected = _utxo(amountSat: 10000);
        when(() => coins.load(walletId: 'w-bitcoin'))
            .thenAnswer((_) async => Ok(const <WalletUtxo>[]));
        cubit.setStateForTest(
          SendState(
            selectedWallet: SendWalletBitcoin(
              _bitcoinWallet(balanceSat: 20000),
            ),
            utxos: [selected],
            selectedUtxos: [selected],
            unsignedPsbt: 'unsigned-psbt',
            signedBitcoinPsbt: 'signed-psbt',
          ),
        );

        await cubit.loadUtxos();

        expect(cubit.state.utxos, isEmpty);
        expect(cubit.state.selectedUtxos, isEmpty);
        expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
        expect(cubit.state.unsignedPsbt, isNull);
        expect(cubit.state.signedBitcoinPsbt, isNull);
      },
    );
  });

  // A shortfall used to show "Build Failed", the same message as a dead
  // Electrum server or a bad address.
  test('regtest keeps the amount step for a custom fee when estimates are unavailable', () async {
    final cubit = buildCubit();
    addTearDown(cubit.close);
    final wallet = _bitcoinWallet(
      balanceSat: 20000,
      network: BitcoinNetwork.regtest,
    );
    when(() => feeEstimates.estimate(BitcoinNetwork.regtest))
        .thenAnswer((_) async => const Err(FeeEstimateUnavailableFailure()));
    cubit.setStateForTest(
      SendState(
        step: SendStep.amount,
        sendType: SendType.bitcoin,
        selectedWallet: SendWalletBitcoin(wallet),
        paymentRequest: const PaymentRequest.bip21(
          network: BitcoinNetwork.regtest,
          uri: 'bitcoin:bcrt1qrecipient',
          address: 'bcrt1qrecipient',
        ),
        amount: '5000',
        inputAmountCurrencyCode: 'sats',
      ),
    );
    await cubit.onAmountConfirmed();
    // The fee is set in Advanced settings on the amount step.
    expect(cubit.state.step, SendStep.amount);
    expect(cubit.state.failure, isA<SendFeesUnavailableFailure>());
    expect(cubit.state.signedBitcoinPsbt, isNull);
    expect(cubit.state.bitcoinFeesList, isNull);
    expect(cubit.state.liquidFeesList, isNull);
    await cubit.customFeesChanged(const RelativeFee(500));
    expect(cubit.state.failure, isNull);
    expect(cubit.state.selectedFeeOption, FeeSelection.custom);
    expect(cubit.state.signedBitcoinPsbt, isNull);
    verifyZeroInteractions(prepareBitcoinSendUsecase);
    verifyZeroInteractions(broadcastBitcoinTxUsecase);
  });

  for (final manual in [true, false]) {
    test(
      'regtest builds with ${manual ? 'custom fee without estimates' : 'Bitcoin presets without Liquid fees'}',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        final wallet = _bitcoinWallet(
          balanceSat: 20000,
          network: BitcoinNetwork.regtest,
        );
        final fee = manual ? const RelativeFee(500) : _feeOptions().fastest;
        when(() => coins.load(walletId: wallet.id))
            .thenAnswer((_) async => Ok([_utxo(amountSat: 20000)]));
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: wallet.id,
            recipients: any(named: 'recipients'),
            networkFee: fee,
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: any(named: 'selectedOnly'),
            replaceByFee: true,
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenAnswer(
          (_) async => Ok((
            unsignedPsbt: 'unsigned-regtest',
            txSize: 100,
            isToSelf: false,
            recipientAmountsSat: [Sats.fromInt(5000)],
          )),
        );
        when(
          () => calculateBitcoinAbsoluteFeesUsecase.execute(
            psbt: any(named: 'psbt'),
          ),
        ).thenAnswer((_) async => 200);
        when(
          () => signBitcoinTxUsecase.execute(
            psbt: 'unsigned-regtest',
            walletId: wallet.id,
          ),
        ).thenAnswer((_) async => (signedPsbt: 'signed-regtest', txSize: 100));
        cubit.setStateForTest(
          SendState(
            step: SendStep.amount,
            sendType: SendType.bitcoin,
            selectedWallet: SendWalletBitcoin(wallet),
            paymentRequest: const PaymentRequest.bip21(
              network: BitcoinNetwork.regtest,
              uri: 'bitcoin:bcrt1qrecipient',
              address: 'bcrt1qrecipient',
            ),
            confirmedAmountSat: 5000,
            amount: '5000',
            inputAmountCurrencyCode: 'sats',
            bitcoinFeesList: manual ? null : _feeOptions(),
            selectedFeeOption: manual
                ? FeeSelection.custom
                : FeeSelection.fastest,
            customFee: manual ? fee : null,
          ),
        );
        await cubit.createTransaction();
        expect(cubit.state.signedBitcoinPsbt, 'signed-regtest');
        expect(cubit.state.failure, isNull);
        final recipients =
            verify(
                  () => prepareBitcoinSendUsecase.execute(
                    walletId: wallet.id,
                    recipients: captureAny(named: 'recipients'),
                    networkFee: fee,
                    selectedInputs: any(named: 'selectedInputs'),
                    selectedOnly: any(named: 'selectedOnly'),
                    replaceByFee: true,
                    hasFrozenInputs: any(named: 'hasFrozenInputs'),
                  ),
                ).captured.single
                as List<BitcoinTransactionRecipient>;
        expect(recipients.single.address, 'bcrt1qrecipient');
        expect(recipients.single.amountSat, Sats.fromInt(5000));
        verifyZeroInteractions(feeEstimates);
      },
    );
  }

  group('SendCubit.createTransaction shortfalls', () {
    test(
      'a selected coin that disappears is unavailable, not insufficient',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        final selected = _utxo(amountSat: 10000);
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: any(named: 'walletId'),
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: true,
            replaceByFee: any(named: 'replaceByFee'),
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenThrow(NoSpendableUtxoException('selected coin disappeared'));
        when(() => coins.load(walletId: any(named: 'walletId')))
            .thenAnswer((_) async => Ok([selected]));
        cubit.setStateForTest(
          SendState(
            step: SendStep.amount,
            sendType: SendType.bitcoin,
            selectedWallet: SendWalletBitcoin(
              _bitcoinWallet(balanceSat: 20000),
            ),
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'bc1-address',
              isTestnet: false,
            ),
            amount: '5000',
            confirmedAmountSat: 5000,
            inputAmountCurrencyCode: 'sats',
            bitcoinFeesList: _feeOptions(),
            liquidFeesList: _feeOptions(),
            selectedUtxos: [selected],
          ),
        );

        when(() => coins.load(walletId: any(named: 'walletId')))
            .thenAnswer((_) async => Ok([selected]));
        when(() => consolidation.isRequired(any()))
            .thenAnswer((_) async => const Ok(false));

        await cubit.createTransaction();

        expect(cubit.state.failure, isA<SendSelectedCoinsUnavailableFailure>());
        expect(
          cubit.state.failure,
          isNot(isA<SendSelectedCoinsInsufficientFailure>()),
        );
      },
    );

    test(
      'a shortfall at build time is an insufficient-balance failure',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        when(
          () => prepareLiquidSendUsecase.execute(
            walletId: any(named: 'walletId'),
            address: any(named: 'address'),
            feeRate: any(named: 'feeRate'),
            amountSat: any(named: 'amountSat'),
            drain: any(named: 'drain'),
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenAnswer(
          (_) async => const Err(SendInsufficientFundsForFeesFailure()),
        );
        when(() => coins.load(walletId: any(named: 'walletId')))
            .thenAnswer((_) async => Ok(<WalletUtxo>[]));
        cubit.setStateForTest(
          SendState(
            step: SendStep.amount,
            sendType: SendType.liquid,
            selectedWallet: SendWalletBitcoin(_liquidWallet(balanceSat: 20000)),
            paymentRequest: const PaymentRequest.liquid(
              address: 'lq1-address',
              isTestnet: false,
            ),
            amount: '19998',
            inputAmountCurrencyCode: 'sats',
            liquidFeesList: _feeOptions(),
            bitcoinFeesList: _feeOptions(),
          ),
        );

        when(() => consolidation.isRequired(any()))
            .thenAnswer((_) async => const Ok(false));

        await cubit.createTransaction();

        expect(cubit.state.failure, isA<SendInsufficientFundsForFeesFailure>());
        expect(cubit.state.failure, isNot(isA<SendTransactionBuildFailure>()));
        // and it must not move on to confirm with no transaction built
        expect(cubit.state.step, SendStep.amount);
      },
    );

    // With hand-picked coins the amount was only checked against the whole
    // balance, so the shortfall may be the selection rather than the fee.
    test(
      'with hand-picked coins the message identifies selection shortfall',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        when(
          () => prepareBitcoinSendUsecase.execute(
            walletId: any(named: 'walletId'),
            recipients: any(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            selectedInputs: any(named: 'selectedInputs'),
            selectedOnly: true,
            replaceByFee: any(named: 'replaceByFee'),
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).thenThrow(InsufficientFundsException('needed 5000, available 1000'));
        final selected = _utxo(amountSat: 1000);
        // loadUtxos() filters the selection against the wallet's current UTXOs,
        // so the picked coin has to be in the list or the selection is dropped.
        when(() => coins.load(walletId: any(named: 'walletId')))
            .thenAnswer((_) async => Ok([selected]));
        cubit.setStateForTest(
          SendState(
            step: SendStep.amount,
            sendType: SendType.bitcoin,
            selectedWallet: SendWalletBitcoin(
              _bitcoinWallet(balanceSat: 20000),
            ),
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'bc1-address',
              isTestnet: false,
            ),
            amount: '5000',
            confirmedAmountSat: 5000,
            inputAmountCurrencyCode: 'sats',
            liquidFeesList: _feeOptions(),
            bitcoinFeesList: _feeOptions(),
            selectedUtxos: [selected],
          ),
        );

        await cubit.createTransaction();

        expect(
          cubit.state.failure,
          isA<SendSelectedCoinsInsufficientFailure>(),
        );
        expect(
          cubit.state.failure,
          isNot(isA<SendInsufficientFundsForFeesFailure>()),
        );
        final captured = verify(
          () => prepareBitcoinSendUsecase.execute(
            walletId: any(named: 'walletId'),
            recipients: captureAny(named: 'recipients'),
            networkFee: any(named: 'networkFee'),
            selectedInputs: captureAny(named: 'selectedInputs'),
            selectedOnly: true,
            replaceByFee: any(named: 'replaceByFee'),
            hasFrozenInputs: any(named: 'hasFrozenInputs'),
          ),
        ).captured;
        final recipients = captured[0] as List<BitcoinTransactionRecipient>;
        expect(recipients.single.amountSat, Sats.fromInt(5000));
        expect(captured[1] as List<WalletUtxo>, [selected]);
      },
    );

    // #2337: frozen coins cause a shortfall too, and only the generic failure
    // reaches the "manage coins" hint that tells the user what to do.
    test('with frozen coins the message stays generic', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: any(named: 'walletId'),
          recipients: any(named: 'recipients'),
          networkFee: any(named: 'networkFee'),
          selectedInputs: any(named: 'selectedInputs'),
          replaceByFee: any(named: 'replaceByFee'),
          hasFrozenInputs: any(named: 'hasFrozenInputs'),
        ),
      ).thenThrow(InsufficientFundsException('needed 10000, available 5000'));
      when(
        () => coins.load(walletId: any(named: 'walletId')),
      ).thenAnswer((_) async => Ok([_utxo(amountSat: 15000, isFrozen: true)]));
      cubit.setStateForTest(
        SendState(
          step: SendStep.amount,
          sendType: SendType.bitcoin,
          selectedWallet: SendWalletBitcoin(_bitcoinWallet(balanceSat: 20000)),
          paymentRequest: const PaymentRequest.bitcoin(
            address: 'bc1-address',
            isTestnet: false,
          ),
          // Fits the 20000 balance, but 15000 of it is frozen.
          amount: '10000',
          inputAmountCurrencyCode: 'sats',
          liquidFeesList: _feeOptions(),
          bitcoinFeesList: _feeOptions(),
        ),
      );

      await cubit.onAmountConfirmed();

      expect(cubit.state.frozenBalanceSat, 15000);
      expect(cubit.state.failure, isA<SendInsufficientBalanceFailure>());
      expect(
        cubit.state.failure,
        isNot(isA<SendInsufficientFundsForFeesFailure>()),
      );
    });
  });

  group('SP amount gate', () {
    late _MockValidateSpAmountForSendUsecase validateSpAmount;

    _TestableSendCubit spCubit() => buildCubit(
      isSpMode: true,
      validateSpAmountForSendUsecase: validateSpAmount,
    );

    void stubAmount(Result<Sats, SendFailure> result) =>
        when(() => validateSpAmount.execute(any()))
            .thenAnswer((_) async => result);

    // Mirrors what the SP flow has by the amount step: the synthetic SP wallet
    // from loadWalletWithRatesAndFees and the stand-in bitcoin payment request
    // built by _confirmSpRecipient.
    void seedAmount(_TestableSendCubit cubit, String amount) =>
        cubit.setStateForTest(
          SendState(
            step: SendStep.amount,
            sendType: SendType.bitcoin,
            selectedWallet: SendWalletBitcoin(
              _bitcoinWallet(balanceSat: 20000),
            ),
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'sp-address',
              isTestnet: false,
            ),
            amount: amount,
            inputAmountCurrencyCode: 'sats',
            bitcoinFeesList: _feeOptions(),
          ),
        );

    setUp(() {
      validateSpAmount = _MockValidateSpAmountForSendUsecase();
    });

    test('an amount above the balance stays on the amount step', () async {
      stubAmount(const Err(SendInsufficientBalanceFailure('exceeds')));
      final cubit = spCubit();
      seedAmount(cubit, '50000');

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isA<SendInsufficientBalanceFailure>());
      expect(cubit.state.step, SendStep.amount);
      expect(cubit.state.amountConfirmedClicked, isFalse);
    });

    test('a zero amount reports out-of-bounds, not insufficient', () async {
      stubAmount(
        const Err(SendAmountOutOfBoundsFailure(logMessage: 'below minimum')),
      );
      final cubit = spCubit();
      seedAmount(cubit, '0');

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isA<SendAmountOutOfBoundsFailure>());
      expect(cubit.state.step, SendStep.amount);
    });

    test('the raw SP log message never becomes the send failure', () async {
      stubAmount(const Err(SendInsufficientBalanceFailure('exceeds')));
      final cubit = spCubit();
      seedAmount(cubit, '50000');

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isA<SendInsufficientBalanceFailure>());
      expect(cubit.state.failure!.logMessage, 'exceeds');
    });

    test('the stand-in wallet carries the SP balance and network', () async {
      final refreshSp = _MockRefreshSpWalletForSendUsecase();
      when(refreshSp.execute).thenAnswer(
        (_) async => Ok<SpSendWallet?, SendFailure>(
          SpSendWallet(
            balanceSat: BigInt.from(1000),
            network: BitcoinNetwork.testnet,
          ),
        ),
      );
      final cubit = buildCubit(
        isSpMode: true,
        spWalletLabel: 'Silent Payments',
        refreshSpWalletForSendUsecase: refreshSp,
      );

      await cubit.loadWalletWithRatesAndFees();

      final wallet = cubit.state.selectedWallet!;
      expect(wallet, isA<SendWalletSp>());
      expect(wallet.label, 'Silent Payments');
      expect(wallet.balanceSat, BigInt.from(1000));
      expect(wallet.network, BitcoinNetwork.testnet);
      // Nothing is ever signed against the SP wallet, so it claims no signer,
      // no script type and no derivation path rather than inventing them.
      expect(wallet.scriptType, isNull);
      expect(wallet.signerDevice, isNull);
      expect(wallet.derivationPath, isNull);
      expect(wallet.signsLocally, isFalse);
      expect(wallet.signsRemotely, isFalse);
      expect(
        cubit.state.selectedBitcoinWallet,
        isNull,
        reason: 'there is no wallet entity behind a silent payments send',
      );
    });

    test('no SP wallet leaves the selection empty', () async {
      final refreshSp = _MockRefreshSpWalletForSendUsecase();
      when(refreshSp.execute)
          .thenAnswer((_) async => const Ok<SpSendWallet?, SendFailure>(null));
      final cubit = buildCubit(
        isSpMode: true,
        refreshSpWalletForSendUsecase: refreshSp,
      );

      await cubit.loadWalletWithRatesAndFees();

      expect(cubit.state.selectedWallet, isNull);
      expect(cubit.state.wallets, isEmpty);
    });

    test('a valid amount is not blocked by the gate', () async {
      stubAmount(Ok(Sats.fromInt(1000)));
      final cubit = spCubit();
      seedAmount(cubit, '1000');

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isNot(isA<SendInsufficientBalanceFailure>()));
      expect(cubit.state.failure, isNot(isA<SendAmountOutOfBoundsFailure>()));
      verify(() => validateSpAmount.execute(Sats.fromInt(1000))).called(1);
    });
  });

  group('internal recipient admission', () {
    late _MockPrepareInternalRecipient prepare;
    late Completer<Result<PreparedInternalRecipient, SendFailure>> pending;

    _TestableSendCubit start() {
      prepare = _MockPrepareInternalRecipient();
      pending = Completer<Result<PreparedInternalRecipient, SendFailure>>();
      when(
        () => prepare.execute(
          walletId: 'destination',
          wallets: any(named: 'wallets'),
          request: any(named: 'request'),
          excludedAddresses: any(named: 'excludedAddresses'),
          fixedSourceWalletId: any(named: 'fixedSourceWalletId'),
        ),
      ).thenAnswer((_) => pending.future);
      final cubit = buildCubit(prepareInternalRecipientUsecase: prepare);
      cubit.setStateForTest(
        SendState(
          wallets: [_bitcoinLocalWallet()],
          paymentRequest: const PaymentRequest.bitcoin(
            address: 'primary',
            isTestnet: false,
          ),
          recipientDrafts: const [
            (
              id: 0,
              address: 'primary',
              amount: '',
              receivesRemainder: false,
              isValid: true,
            ),
          ],
        ),
      );
      addTearDown(cubit.close);
      return cubit;
    }

    test(
      'cancelled address issuance never adds an empty or stale draft',
      () async {
        final cubit = start();
        final adding = cubit.addInternalRecipient('destination');
        expect(cubit.state.addingInternalRecipient, isTrue);
        cubit.cancelPendingInternalRecipient();
        pending.complete(Ok((wallet: _bitcoinLocalWallet(), address: 'fresh')));
        await adding;
        expect(cubit.state.addingInternalRecipient, isFalse);
        expect(cubit.state.recipientDrafts, hasLength(1));
        expect(cubit.state.internalRecipientWallets, isEmpty);
      },
    );

    test(
      'cannot continue while an internal receive address is pending',
      () async {
        final cubit = start();
        final adding = cubit.addInternalRecipient('destination');
        await cubit.continueOnAddressConfirmed();
        expect(cubit.state.step, SendStep.address);
        expect(cubit.state.addingInternalRecipient, isTrue);
        cubit.cancelPendingInternalRecipient();
        pending.complete(const Err(SendInvalidPaymentRequestFailure()));
        await adding;
      },
    );

    test('a late receive result cannot alter another step', () async {
      final cubit = start();
      final adding = cubit.addInternalRecipient('destination');
      cubit.setStateForTest(cubit.state.copyWith(step: SendStep.amount));
      pending.complete(Ok((wallet: _bitcoinLocalWallet(), address: 'fresh')));
      await adding;
      expect(cubit.state.step, SendStep.amount);
      expect(cubit.state.recipientDrafts, hasLength(1));
      expect(cubit.state.addingInternalRecipient, isFalse);
    });

    test('receive failure leaves the recipient list intact', () async {
      final cubit = start();
      final adding = cubit.addInternalRecipient('destination');
      pending.complete(const Err(SendInvalidPaymentRequestFailure()));
      await adding;
      expect(cubit.state.recipientDrafts, hasLength(1));
      expect(cubit.state.addingInternalRecipient, isFalse);
      expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
    });
  });

  group('SP build and broadcast', () {
    late _MockValidateSpRecipientForSendUsecase validateRecipient;
    late _MockPrepareSpPaymentForSendUsecase prepare;
    late _MockSendSpPaymentForSendUsecase send;

    SilentTxDraft draft({int fee = 200, int output = 800}) => SilentTxDraft(
      id: 'draft-1',
      inputs: const [],
      outputs: [
        SilentRecipientStandard(
          address: SilentAddress('bc1-address'),
          amountSat: Sats.fromInt(output),
          isMax: false,
        ),
      ],
      feeSat: Sats.fromInt(fee),
      changeSat: Sats.zero,
    );

    _TestableSendCubit spCubit() => buildCubit(
      isSpMode: true,
      validateSpRecipientForSendUsecase: validateRecipient,
      prepareSpPaymentForSendUsecase: prepare,
      sendSpPaymentForSendUsecase: send,
    );

    void seedConfirm(_TestableSendCubit cubit, {bool sendMax = false}) =>
        cubit.setStateForTest(
          SendState(
            step: SendStep.confirm,
            sendType: SendType.bitcoin,
            selectedWallet: SendWalletBitcoin(
              _bitcoinWallet(balanceSat: 20000),
            ),
            paymentRequest: const PaymentRequest.bitcoin(
              address: 'bc1-address',
              isTestnet: false,
            ),
            amount: '1000',
            inputAmountCurrencyCode: 'sats',
            sendMax: sendMax,
            // Both lists: createTransaction reloads fees when either is null.
            bitcoinFeesList: _feeOptions(),
            liquidFeesList: _feeOptions(),
          ),
        );

    setUp(() {
      validateRecipient = _MockValidateSpRecipientForSendUsecase();
      prepare = _MockPrepareSpPaymentForSendUsecase();
      send = _MockSendSpPaymentForSendUsecase();
      // Explicit args, not any(): the values the cubit passes are part of what
      // this group is checking.
      when(
        () => validateRecipient.execute(
          input: 'bc1-address',
          amountSat: Sats.fromInt(1000),
          isMax: false,
        ),
      ).thenAnswer(
        (_) async => Ok(
          SilentRecipientStandard(
            address: SilentAddress('bc1-address'),
            amountSat: Sats.fromInt(1000),
            isMax: false,
          ),
        ),
      );
      when(
        () => validateRecipient.execute(
          input: 'bc1-address',
          amountSat: Sats.fromInt(1000),
          isMax: true,
        ),
      ).thenAnswer(
        (_) async => Ok(
          SilentRecipientStandard(
            address: SilentAddress('bc1-address'),
            amountSat: Sats.fromInt(1000),
            isMax: true,
          ),
        ),
      );
    });

    test(
      'SP paste validates its card without advancing or loading fees',
      () async {
        final cubit = spCubit();
        addTearDown(cubit.close);
        seedConfirm(cubit);
        cubit.setStateForTest(
          cubit.state.copyWith(step: SendStep.address, paymentRequest: null),
        );
        await cubit.onChangedText('bc1-address');
        expect(cubit.state.step, SendStep.address);
        expect(cubit.state.paymentRequestAddress, 'bc1-address');
        expect(cubit.state.failure, isNull);
        verifyNever(
          () => detectBitcoinStringUsecase.execute(data: any(named: 'data')),
        );
        verifyNever(() => feeEstimates.estimate(any()));
      },
    );

    test(
      'SP validation cannot restore an input cleared while awaiting',
      () async {
        final pending = Completer<Result<SilentRecipient, SendFailure>>();
        when(
          () => validateRecipient.execute(
            input: '1BoatSLRHtKNngkdXEeobR76b53LETtpyT',
            amountSat: Sats.fromInt(1000),
            isMax: false,
          ),
        ).thenAnswer((_) => pending.future);
        final cubit = spCubit();
        addTearDown(cubit.close);
        seedConfirm(cubit);
        cubit.setStateForTest(
          cubit.state.copyWith(step: SendStep.address, paymentRequest: null),
        );
        final validating = cubit.onChangedText(
          '1BoatSLRHtKNngkdXEeobR76b53LETtpyT',
        );
        await cubit.onChangedText('');
        pending.complete(
          Ok(
            SilentRecipientStandard(
              address: SilentAddress('1BoatSLRHtKNngkdXEeobR76b53LETtpyT'),
              amountSat: Sats.fromInt(1000),
              isMax: false,
            ),
          ),
        );
        await validating;
        expect(cubit.state.copiedRawPaymentRequest, isEmpty);
        expect(cubit.state.paymentRequest, isNull);
        expect(cubit.state.step, SendStep.address);
      },
    );

    test('SP validates input rejected by the regular address parser', () async {
      when(() => detectBitcoinStringUsecase.execute(data: 'bc1-address'))
          .thenThrow(const FormatException('unsupported'));
      when(() => feeEstimates.estimate(any()))
          .thenAnswer((_) async => Ok(_feeOptions()));
      final cubit = spCubit();
      addTearDown(cubit.close);
      seedConfirm(cubit);

      await cubit.onChangedText('bc1-address');
      await cubit.continueOnAddressConfirmed();

      expect(cubit.state.step, SendStep.amount);
      expect(cubit.state.failure, isNull);
      expect(cubit.state.paymentRequestAddress, 'bc1-address');
    });

    test(
      'SP scan validates input rejected by the regular address parser',
      () async {
        when(() => detectBitcoinStringUsecase.execute(data: 'bc1-address'))
            .thenThrow(const FormatException('unsupported'));
        when(() => feeEstimates.estimate(any()))
            .thenAnswer((_) async => Ok(_feeOptions()));
        final cubit = spCubit();
        addTearDown(cubit.close);
        seedConfirm(cubit);

        await cubit.scanAndContinue('bc1-address');

        expect(cubit.state.step, SendStep.amount);
        expect(cubit.state.failure, isNull);
        expect(cubit.state.paymentRequestAddress, 'bc1-address');
      },
    );

    test(
      'a wrong-network recipient shows the mismatch, not build failed',
      () async {
        when(
          () => validateRecipient.execute(
            input: 'bc1-address',
            amountSat: Sats.fromInt(1000),
            isMax: false,
          ),
        ).thenAnswer(
          (_) async => const Err<SilentRecipient, SendFailure>(
            SendAddressNetworkMismatchFailure('wrong network'),
          ),
        );
        final cubit = spCubit();
        seedConfirm(cubit);

        await cubit.createTransaction();

        expect(cubit.state.failure, isA<SendAddressNetworkMismatchFailure>());
        verifyNever(
          () => prepare.execute(
            recipients: any(named: 'recipients'),
            fee: any(named: 'fee'),
          ),
        );
      },
    );

    test(
      'an unrecognized recipient shows an invalid address failure',
      () async {
        when(
          () => validateRecipient.execute(
            input: 'bc1-address',
            amountSat: Sats.fromInt(1000),
            isMax: false,
          ),
        ).thenAnswer(
          (_) async => const Err<SilentRecipient, SendFailure>(
            SendInvalidPaymentRequestFailure(logMessage: 'unsupported'),
          ),
        );
        final cubit = spCubit();
        seedConfirm(cubit);

        await cubit.createTransaction();

        expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
      },
    );

    test('a prepare amount failure shows the balance message', () async {
      when(
        () => prepare.execute(
          recipients: any(named: 'recipients'),
          fee: any(named: 'fee'),
        ),
      ).thenAnswer(
        (_) async => const Err<SilentTxDraft, SendFailure>(
          SendInsufficientBalanceFailure('exceeds'),
        ),
      );
      final cubit = spCubit();
      seedConfirm(cubit);

      await cubit.createTransaction();

      expect(cubit.state.failure, isA<SendInsufficientBalanceFailure>());
    });

    test('a prepare failure keeps the flow off the sending step', () async {
      when(
        () => prepare.execute(
          recipients: any(named: 'recipients'),
          fee: any(named: 'fee'),
        ),
      ).thenAnswer(
        (_) async => const Err<SilentTxDraft, SendFailure>(
          SendTransactionBuildFailure('blindbit down'),
        ),
      );
      final cubit = spCubit();
      seedConfirm(cubit);

      await cubit.createTransaction();

      expect(cubit.state.failure, isA<SendTransactionBuildFailure>());
      expect(cubit.state.buildingTransaction, isFalse);
      verifyNever(() => send.execute(draft: any(named: 'draft')));
    });

    test('a successful prepare surfaces the real fee', () async {
      when(
        () => prepare.execute(
          recipients: any(named: 'recipients'),
          fee: any(named: 'fee'),
        ),
      ).thenAnswer((_) async => Ok(draft()));
      final cubit = spCubit();
      seedConfirm(cubit);

      await cubit.createTransaction();

      expect(cubit.state.bitcoinAbsoluteFeesSat, 200);
      expect(cubit.state.failure, isNull);
    });

    test('MAX takes the amount from the built output, not the input', () async {
      when(
        () => prepare.execute(
          recipients: any(named: 'recipients'),
          fee: any(named: 'fee'),
        ),
      ).thenAnswer((_) async => Ok(draft(output: 19800)));
      final cubit = spCubit();
      seedConfirm(cubit, sendMax: true);

      await cubit.createTransaction();

      // The fee comes out of the sent amount on MAX, so the confirm page must
      // show what the build produced rather than what was typed.
      expect(cubit.state.confirmedAmountSat, 19800);
      expect(cubit.preparedMaxAmountSat, 19800);
    });

    test('broadcasting without a draft fails instead of sending', () async {
      final cubit = spCubit();
      seedConfirm(cubit);

      await cubit.onConfirmTransactionClicked();

      expect(cubit.state.failure, isA<SendTransactionBuildFailure>());
      expect(cubit.state.step, SendStep.confirm);
      verifyNever(() => send.execute(draft: any(named: 'draft')));
    });

    test(
      'a broadcast failure returns to confirm and keeps the draft',
      () async {
        when(
          () => prepare.execute(
            recipients: any(named: 'recipients'),
            fee: any(named: 'fee'),
          ),
        ).thenAnswer((_) async => Ok(draft()));
        when(() => send.execute(draft: any(named: 'draft'))).thenAnswer(
          (_) async => const Err<String, SendFailure>(
            SendTransactionConfirmationFailure(
              isBroadcastFailure: true,
              logMessage: 'inputs changed',
            ),
          ),
        );
        final cubit = spCubit();
        seedConfirm(cubit);
        await cubit.createTransaction();

        await cubit.onConfirmTransactionClicked();

        expect(cubit.state.failure, isA<SendTransactionConfirmationFailure>());
        expect(cubit.state.step, SendStep.confirm);
        expect(cubit.state.broadcastingTransaction, isFalse);
      },
    );

    test(
      'a successful broadcast records the txid and lands on success',
      () async {
        when(
          () => prepare.execute(
            recipients: any(named: 'recipients'),
            fee: any(named: 'fee'),
          ),
        ).thenAnswer((_) async => Ok(draft()));
        when(() => send.execute(draft: any(named: 'draft')))
            .thenAnswer((_) async => const Ok<String, SendFailure>('the-txid'));
        final cubit = spCubit();
        seedConfirm(cubit);
        await cubit.createTransaction();

        await cubit.onConfirmTransactionClicked();

        expect(cubit.state.txId, 'the-txid');
        expect(cubit.state.step, SendStep.success);
        expect(cubit.state.failure, isNull);
      },
    );

    test('a repeated confirm tap only starts one SP broadcast', () async {
      when(
        () => prepare.execute(
          recipients: any(named: 'recipients'),
          fee: any(named: 'fee'),
        ),
      ).thenAnswer((_) async => Ok(draft()));
      final sendCompleter = Completer<Result<String, SendFailure>>();
      when(() => send.execute(draft: any(named: 'draft')))
          .thenAnswer((_) => sendCompleter.future);
      final cubit = spCubit();
      seedConfirm(cubit);
      await cubit.createTransaction();

      final first = cubit.onConfirmTransactionClicked();
      await Future<void>.delayed(Duration.zero);
      final second = cubit.onConfirmTransactionClicked();
      await Future<void>.delayed(Duration.zero);

      verify(() => send.execute(draft: any(named: 'draft'))).called(1);
      sendCompleter.complete(const Ok<String, SendFailure>('the-txid'));
      await first;
      await second;
      expect(cubit.state.txId, 'the-txid');
    });
  });

  group('Boltz-first Lightning send', () {
    const invoice = PaymentRequest.bolt11(
      invoice: 'lnbc1-invoice',
      amountSat: 50000,
      paymentHash: 'hash',
      expiresAt: 0,
      isTestnet: false,
    );

    boltz.LnSendSwap boltzSwap({
      String id = 'boltzSend001',
      boltz.SwapStatus status = boltz.SwapStatus.pending,
    }) => boltz.Swap.lnSend(
      id: id,
      keyIndex: 0,
      type: boltz.SwapType.bitcoinToLightning,
      status: status,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'w1',
      invoice: 'lnbc1-invoice',
      paymentAddress: 'bc1plockup',
      paymentAmount: 50500,
    ) as boltz.LnSendSwap;

    SendState lightningAmountState() => SendState(
      step: SendStep.amount,
      sendType: SendType.lightning,
      selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
      paymentRequest: invoice,
      amount: '50000',
      inputAmountCurrencyCode: 'sats',
      bitcoinFeesList: _feeOptions(),
      liquidFeesList: _feeOptions(),
    );

    void stubRoute(SwapRoute route) =>
        when(() => getSendSwapRouteUsecase.execute())
            .thenAnswer((_) async => route);

    void stubCreate(Result<boltz.LnSendSwap, boltz.SwapsFailure> result) =>
        when(
          () => createBoltzSendSwapUsecase.execute(
            wallet: any(named: 'wallet'),
            invoice: any(named: 'invoice'),
          ),
        ).thenAnswer((_) async => result);

    void stubExchangeQuoteFailure() => when(
      () => getSendSwapQuoteUsecase.execute(
        wallet: any(named: 'wallet'),
        amountSat: any(named: 'amountSat'),
      ),
    ).thenAnswer((_) async => const Err(SendInvoiceExpiredFailure()));

    void verifyNoExchangeQuote() => verifyNever(
      () => getSendSwapQuoteUsecase.execute(
        wallet: any(named: 'wallet'),
        amountSat: any(named: 'amountSat'),
      ),
    );

    void stubLockupBuild() {
      when(() => coins.load(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok(<WalletUtxo>[]));
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: 'w1',
          recipients: any(
            named: 'recipients',
            that: _paysTo('bc1plockup', amountSat: 50500),
          ),
          networkFee: any(named: 'networkFee'),
          selectedInputs: any(named: 'selectedInputs'),
          replaceByFee: any(named: 'replaceByFee'),
        ),
      ).thenAnswer(
        (_) async => Ok((
          unsignedPsbt: 'lockup-unsigned',
          txSize: 150,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(50500)],
        )),
      );
      when(
        () => calculateBitcoinAbsoluteFeesUsecase.execute(
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async => 300);
      when(
        () => verifyChainSwapAmountSendUsecase.execute(
          psbtOrPset: any(named: 'psbtOrPset'),
          swap: any(named: 'swap'),
          walletId: any(named: 'walletId'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => signBitcoinTxUsecase.execute(
          psbt: 'lockup-unsigned',
          walletId: 'w1',
        ),
      ).thenAnswer((_) async => (signedPsbt: 'lockup-signed', txSize: 150));
    }

    test('creates a Boltz swap and signs its verified lockup', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltz);
      stubCreate(Ok(boltzSwap()));
      stubLockupBuild();
      cubit.setStateForTest(lightningAmountState());

      await cubit.onAmountConfirmed();

      expect(cubit.state.lightningSwap?.id, 'boltzSend001');
      expect(cubit.state.lightningOrder, isNull);
      expect(cubit.state.step, SendStep.confirm);
      expect(cubit.state.signedBitcoinPsbt, 'lockup-signed');
      verify(
        () => verifyChainSwapAmountSendUsecase.execute(
          psbtOrPset: 'lockup-unsigned',
          swap: boltzSwap(),
          walletId: 'w1',
        ),
      ).called(1);
      verify(() => watchSwapUsecase.execute('boltzSend001')).called(1);
      verifyNoExchangeQuote();
    });

    test('going back from confirm drops the swap and its watch', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltz);
      stubCreate(Ok(boltzSwap()));
      stubLockupBuild();
      cubit.setStateForTest(lightningAmountState());
      await cubit.onAmountConfirmed();
      expect(cubit.state.lightningSwap, isNotNull);

      cubit.backClicked();

      expect(cubit.state.lightningSwap, isNull);
      expect(cubit.state.boltzLockupAddress, isNull);
    });

    test('a new recipient drops the swap before anything is built', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltz);
      stubCreate(Ok(boltzSwap()));
      stubLockupBuild();
      cubit.setStateForTest(lightningAmountState());
      await cubit.onAmountConfirmed();
      cubit.backClicked();
      cubit.backClicked();

      when(
        () =>
            detectBitcoinStringUsecase.execute(data: 'bc1qnewrecipientaddress'),
      ).thenAnswer(
        (_) async => const PaymentRequest.bitcoin(
          address: 'bc1qnewrecipientaddress',
          isTestnet: false,
        ),
      );
      await cubit.onChangedText('bc1qnewrecipientaddress');

      expect(cubit.state.lightningSwap, isNull);
      expect(cubit.state.boltzLockupAddress, isNull);
    });

    test('Boltz unavailable without the opt-in surfaces a failure', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltz);
      stubCreate(const Err(boltz.SwapsBoltzUnavailableFailure()));
      cubit.setStateForTest(lightningAmountState());

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isA<SendSwapCreationFailure>());
      expect(cubit.state.creatingSwap, isFalse);
      verifyNoExchangeQuote();
    });

    test('falls back to the exchange when the user opted in', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltzWithExchangeFallback);
      stubCreate(const Err(boltz.SwapsBoltzUnavailableFailure()));
      stubExchangeQuoteFailure();
      cubit.setStateForTest(lightningAmountState());

      await cubit.onAmountConfirmed();

      verify(
        () => getSendSwapQuoteUsecase.execute(
          wallet: any(named: 'wallet'),
          amountSat: any(named: 'amountSat'),
        ),
      ).called(1);
      expect(cubit.state.lightningSwap, isNull);
    });

    test('a Boltz refusal never falls back', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltzWithExchangeFallback);
      stubCreate(const Err(boltz.SwapsBoltzRejectedFailure()));
      cubit.setStateForTest(lightningAmountState());

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isA<SendSwapCreationFailure>());
      verifyNoExchangeQuote();
    });

    test('an amount below the Boltz minimum reports the minimum', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltz);
      stubCreate(
        const Err(
          boltz.SwapsAmountOutOfLimitsFailure(minSat: 100000, maxSat: 2000000),
        ),
      );
      cubit.setStateForTest(lightningAmountState());

      await cubit.onAmountConfirmed();

      final failure = cubit.state.failure as SendAmountOutOfBoundsFailure;
      expect(failure.minimumSat, BigInt.from(100000));
      expect(failure.maximumSat, isNull);
    });

    test(
      'unreadable Payjoin reservations create no swap and ask for a relaunch',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        stubRoute(SwapRoute.boltz);
        when(() => validateBitcoinSelectionUsecase.execute(walletId: 'w1'))
            .thenAnswer((_) async => const Err(SendUnexpectedFailure()));
        cubit.setStateForTest(lightningAmountState());

        await cubit.onAmountConfirmed();

        expect(cubit.state.failure, isA<SendRelaunchRequiredFailure>());
        verifyNever(
          () => createBoltzSendSwapUsecase.execute(
            wallet: any(named: 'wallet'),
            invoice: any(named: 'invoice'),
          ),
        );
      },
    );

    test('readable Payjoin reservations let the swap be created', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltz);
      when(() => validateBitcoinSelectionUsecase.execute(walletId: 'w1'))
          .thenAnswer((_) async => const Ok(null));
      stubCreate(const Err(boltz.SwapsBoltzRejectedFailure()));
      cubit.setStateForTest(lightningAmountState());

      await cubit.onAmountConfirmed();

      expect(cubit.state.failure, isNot(isA<SendRelaunchRequiredFailure>()));
      verify(
        () => createBoltzSendSwapUsecase.execute(
          wallet: any(named: 'wallet'),
          invoice: any(named: 'invoice'),
        ),
      ).called(1);
    });

    test('an exchange-only route never asks Boltz', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubExchangeQuoteFailure();
      cubit.setStateForTest(lightningAmountState());

      await cubit.onAmountConfirmed();

      verifyNever(
        () => createBoltzSendSwapUsecase.execute(
          wallet: any(named: 'wallet'),
          invoice: any(named: 'invoice'),
        ),
      );
    });

    test(
      'an amountless invoice goes to the exchange with the typed amount',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        stubRoute(SwapRoute.boltz);
        stubExchangeQuoteFailure();
        cubit.setStateForTest(
          lightningAmountState().copyWith(
            paymentRequest: const PaymentRequest.bolt11(
              invoice: 'lnbc1-amountless',
              amountSat: 0,
              paymentHash: 'hash',
              expiresAt: 0,
              isTestnet: false,
            ),
          ),
        );

        await cubit.onAmountConfirmed();

        verifyNever(
          () => createBoltzSendSwapUsecase.execute(
            wallet: any(named: 'wallet'),
            invoice: any(named: 'invoice'),
          ),
        );
        verify(
          () => getSendSwapQuoteUsecase.execute(
            wallet: any(named: 'wallet'),
            amountSat: BigInt.from(50000),
          ),
        ).called(1);
      },
    );

    SendState sendingLockup({boltz.LnSendSwap? swap}) => SendState(
      step: SendStep.sending,
      sendType: SendType.lightning,
      selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
      paymentRequest: invoice,
      lightningSwap: swap ?? boltzSwap(),
      signedBitcoinPsbt: 'lockup-signed',
      bitcoinAbsoluteFeesSat: 300,
    );

    void stubLockupBroadcast(Future<String> Function() answer) => when(
      () => broadcastBitcoinTxUsecase.execute(
        'lockup-signed',
        isPsbt: any(named: 'isPsbt'),
        network: any(named: 'network'),
        walletId: any(named: 'walletId'),
      ),
    ).thenAnswer((_) => answer());

    void stubStoredLockup(Result<boltz.Swap, boltz.SwapsFailure> result) =>
        when(
          () => recordPendingLockup.execute(
            swapId: 'boltzSend001',
            signedTx: 'lockup-signed',
          ),
        ).thenAnswer((_) async => result);

    test('stores the signed lockup before broadcasting it', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubStoredLockup(Ok(boltzSwap()));
      stubLockupBroadcast(() async => 'lockup-txid');
      when(
        () => recordSwapLockupUsecase.execute(
          swapId: any(named: 'swapId'),
          txid: any(named: 'txid'),
          lockupFeeSat: any(named: 'lockupFeeSat'),
        ),
      ).thenAnswer((_) async => Ok(boltzSwap()));
      cubit.setStateForTest(sendingLockup());

      await cubit.broadcastTransaction();

      verifyInOrder([
        () => recordPendingLockup.execute(
          swapId: 'boltzSend001',
          signedTx: 'lockup-signed',
        ),
        () => broadcastBitcoinTxUsecase.execute(
          'lockup-signed',
          isPsbt: any(named: 'isPsbt'),
          network: any(named: 'network'),
          walletId: any(named: 'walletId'),
        ),
      ]);
    });

    test('broadcasts nothing when the lockup cannot be stored', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubStoredLockup(const Err(boltz.SwapsUnexpectedFailure('store')));
      cubit.setStateForTest(sendingLockup());

      await cubit.broadcastTransaction();

      verifyNever(
        () => broadcastBitcoinTxUsecase.execute(
          any(),
          isPsbt: any(named: 'isPsbt'),
          network: any(named: 'network'),
          walletId: any(named: 'walletId'),
        ),
      );
      expect(cubit.state.failure, isA<SendTransactionConfirmationFailure>());
    });

    test('a broadcast the node rejected forgets the lockup', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubStoredLockup(Ok(boltzSwap()));
      stubLockupBroadcast(
        () async => throw CategorizedBroadcastException(
          BroadcastFailureCategory.rejected,
        ),
      );
      cubit.setStateForTest(sendingLockup());

      await cubit.broadcastTransaction();

      verify(() => dropPendingLockup.execute('boltzSend001')).called(1);
    });

    test('a broadcast with an unclear outcome keeps the lockup', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubStoredLockup(Ok(boltzSwap()));
      stubLockupBroadcast(
        () async => throw CategorizedBroadcastException(
          BroadcastFailureCategory.connection,
        ),
      );
      cubit.setStateForTest(sendingLockup());

      await cubit.broadcastTransaction();

      verifyNever(() => dropPendingLockup.execute(any()));
      expect(cubit.state.hasBroadcastFailure, isTrue);
    });

    test('a lockup still being confirmed refuses a rebuild', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      cubit.setStateForTest(
        sendingLockup(
          swap: boltzSwap().copyWith(pendingLockupTx: 'lockup-signed'),
        ),
      );

      expect(await cubit.createTransaction(), isFalse);
      expect(cubit.state.hasBroadcastFailure, isTrue);
    });

    test('broadcast records the lockup on the swap', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final funded = boltzSwap(status: boltz.SwapStatus.paid);
      when(
        () => broadcastBitcoinTxUsecase.execute(
          'lockup-signed',
          isPsbt: any(named: 'isPsbt'),
          network: any(named: 'network'),
          walletId: any(named: 'walletId'),
        ),
      ).thenAnswer((_) async => 'lockup-txid');
      when(
        () => recordSwapLockupUsecase.execute(
          swapId: 'boltzSend001',
          txid: 'lockup-txid',
          lockupFeeSat: 300,
        ),
      ).thenAnswer((_) async => Ok(funded));
      when(
        () => recordPendingLockup.execute(
          swapId: 'boltzSend001',
          signedTx: 'lockup-signed',
        ),
      ).thenAnswer((_) async => Ok(boltzSwap()));
      cubit.setStateForTest(
        SendState(
          step: SendStep.sending,
          sendType: SendType.lightning,
          selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
          paymentRequest: invoice,
          lightningSwap: boltzSwap(),
          signedBitcoinPsbt: 'lockup-signed',
          bitcoinAbsoluteFeesSat: 300,
        ),
      );

      await cubit.broadcastTransaction();

      verify(
        () => recordSwapLockupUsecase.execute(
          swapId: 'boltzSend001',
          txid: 'lockup-txid',
          lockupFeeSat: 300,
        ),
      ).called(1);
      expect(cubit.state.txId, 'lockup-txid');
      expect(cubit.state.lightningSwap?.status, boltz.SwapStatus.paid);
      expect(cubit.state.step, SendStep.success);
    });

    test(
      'a paid invoice moves the send to success; other swaps are ignored',
      () async {
        final updates =
            StreamController<Result<boltz.Swap, boltz.SwapsFailure>>();
        addTearDown(updates.close);
        when(() => watchSwapUsecase.execute('boltzSend001'))
            .thenAnswer((_) => updates.stream);
        final cubit = buildCubit();
        addTearDown(cubit.close);
        stubRoute(SwapRoute.boltz);
        stubCreate(Ok(boltzSwap()));
        stubLockupBuild();
        cubit.setStateForTest(lightningAmountState());
        await cubit.onAmountConfirmed();

        updates.add(
          Ok(boltzSwap(id: 'otherSwap001', status: boltz.SwapStatus.canCoop)),
        );
        await pumpEventQueue();
        expect(cubit.state.step, SendStep.confirm);
        expect(cubit.state.lightningSwap?.status, boltz.SwapStatus.pending);

        updates.add(Ok(boltzSwap(status: boltz.SwapStatus.canCoop)));
        await pumpEventQueue();
        expect(cubit.state.step, SendStep.success);
        expect(cubit.state.isLnInvoicePaid, isTrue);
      },
    );
  });

  group('Boltz-first cross-chain send', () {
    const liquidRequest = PaymentRequest.bip21(
      network: LiquidNetwork.mainnet,
      uri: 'liquidnetwork:lq1recipient?amount=0.0005',
      address: 'lq1recipient',
      amountSat: 50000,
    );

    boltz.ChainSwap chainSwap({
      String id = 'boltzChain01',
      boltz.SwapStatus status = boltz.SwapStatus.pending,
    }) => boltz.Swap.chain(
      id: id,
      keyIndex: 0,
      type: boltz.SwapType.bitcoinToLiquid,
      status: status,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'w1',
      paymentAddress: 'bc1pchainlockup',
      paymentAmount: 50600,
      receiveAddress: 'lq1recipient',
    ) as boltz.ChainSwap;

    SendState crossChainState({
      PaymentRequest paymentRequest = liquidRequest,
    }) => SendState(
      step: SendStep.address,
      sendType: SendType.liquid,
      selectedWallet: SendWalletBitcoin(_bitcoinLocalWallet()),
      paymentRequest: paymentRequest,
      amount: '50000',
      inputAmountCurrencyCode: 'sats',
      bitcoinFeesList: _feeOptions(),
      liquidFeesList: _feeOptions(),
    );

    void stubRoute(SwapRoute route) =>
        when(() => getSendSwapRouteUsecase.execute())
            .thenAnswer((_) async => route);

    void stubFees(
      Result<(boltz.SwapLimits, boltz.SwapFees), boltz.SwapsFailure> result,
    ) => when(
      () => getSwapLimitsAndFeesUsecase.execute(boltz.SwapType.bitcoinToLiquid),
    ).thenAnswer((_) async => result);

    const fees = Ok<(boltz.SwapLimits, boltz.SwapFees), boltz.SwapsFailure>((
      boltz.SwapLimits(min: 1000, max: 10000000),
      boltz.SwapFees(boltzPercent: 0.1, lockupFee: 100, claimFee: 50),
    ));

    void stubCreateChain(Result<boltz.ChainSwap, boltz.SwapsFailure> result) =>
        when(
          () => createBitcoinToLiquidSwapUsecase.execute(
            sendWalletId: 'w1',
            amountSat: any(named: 'amountSat'),
            destination: any(
              named: 'destination',
              that: _toAddress('lq1recipient'),
            ),
          ),
        ).thenAnswer((_) async => result);

    void stubExchangeQuoteFailure() => when(
      () => getSendCrossChainQuoteUsecase.execute(
        wallet: any(named: 'wallet'),
        amountSat: any(named: 'amountSat'),
        isInAmountFixed: any(named: 'isInAmountFixed'),
      ),
    ).thenAnswer((_) async => const Err(SendInvoiceAmountRequiredFailure()));

    void verifyNoExchangeQuote() => verifyNever(
      () => getSendCrossChainQuoteUsecase.execute(
        wallet: any(named: 'wallet'),
        amountSat: any(named: 'amountSat'),
        isInAmountFixed: any(named: 'isInAmountFixed'),
      ),
    );

    test(
      'creates a Boltz chain swap that pays the requested amount plus fees',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        stubRoute(SwapRoute.boltz);
        stubFees(fees);
        stubCreateChain(Ok(chainSwap()));
        cubit.setStateForTest(crossChainState());

        await cubit.handleChainSwap();

        expect(cubit.state.chainSwap?.id, 'boltzChain01');
        expect(cubit.state.lightningOrder, isNull);
        expect(cubit.state.step, SendStep.confirm);
        expect(cubit.state.confirmedAmountSat, 50000);
        final paid =
            verify(
                  () => createBitcoinToLiquidSwapUsecase.execute(
                    sendWalletId: 'w1',
                    amountSat: captureAny(named: 'amountSat'),
                    destination: any(
                      named: 'destination',
                      that: _toAddress('lq1recipient'),
                    ),
                  ),
                ).captured.single
                as int;
        expect(
          paid,
          const boltz.SwapFees(
            boltzPercent: 0.1,
            lockupFee: 100,
            claimFee: 50,
          ).calculateSwapAmountFromReceivableAmount(50000),
        );
        expect(paid, greaterThan(50000));
        verify(() => watchSwapUsecase.execute('boltzChain01')).called(1);
        verifyNoExchangeQuote();
      },
    );

    test('builds and signs the verified lockup for the chain swap', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      when(() => coins.load(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok(<WalletUtxo>[]));
      when(
        () => prepareBitcoinSendUsecase.execute(
          walletId: 'w1',
          recipients: any(
            named: 'recipients',
            that: _paysTo('bc1pchainlockup', amountSat: 50600),
          ),
          networkFee: any(named: 'networkFee'),
          selectedInputs: any(named: 'selectedInputs'),
          replaceByFee: any(named: 'replaceByFee'),
        ),
      ).thenAnswer(
        (_) async => Ok((
          unsignedPsbt: 'chain-unsigned',
          txSize: 150,
          isToSelf: false,
          recipientAmountsSat: [Sats.fromInt(50600)],
        )),
      );
      when(
        () => calculateBitcoinAbsoluteFeesUsecase.execute(
          psbt: any(named: 'psbt'),
        ),
      ).thenAnswer((_) async => 300);
      when(
        () => verifyChainSwapAmountSendUsecase.execute(
          psbtOrPset: any(named: 'psbtOrPset'),
          swap: any(named: 'swap'),
          walletId: any(named: 'walletId'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => signBitcoinTxUsecase.execute(
          psbt: 'chain-unsigned',
          walletId: 'w1',
        ),
      ).thenAnswer((_) async => (signedPsbt: 'chain-signed', txSize: 150));
      cubit.setStateForTest(
        crossChainState().copyWith(
          step: SendStep.confirm,
          chainSwap: chainSwap(),
          confirmedAmountSat: 50000,
        ),
      );

      await cubit.createTransaction();

      verify(
        () => verifyChainSwapAmountSendUsecase.execute(
          psbtOrPset: 'chain-unsigned',
          swap: chainSwap(),
          walletId: 'w1',
        ),
      ).called(1);
      expect(cubit.state.signedBitcoinPsbt, 'chain-signed');
    });

    test('Boltz unavailable without the opt-in surfaces a failure', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltz);
      stubFees(fees);
      stubCreateChain(const Err(boltz.SwapsBoltzUnavailableFailure()));
      cubit.setStateForTest(crossChainState());

      await cubit.handleChainSwap();

      expect(cubit.state.failure, isA<SendSwapCreationFailure>());
      expect(cubit.state.chainSwap, isNull);
      expect(cubit.state.creatingSwap, isFalse);
      verifyNoExchangeQuote();
    });

    test('falls back to the exchange when the user opted in', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltzWithExchangeFallback);
      stubFees(fees);
      stubCreateChain(const Err(boltz.SwapsBoltzUnavailableFailure()));
      stubExchangeQuoteFailure();
      cubit.setStateForTest(crossChainState());

      await cubit.handleChainSwap();

      verify(
        () => getSendCrossChainQuoteUsecase.execute(
          wallet: any(named: 'wallet'),
          amountSat: BigInt.from(50000),
          isInAmountFixed: false,
        ),
      ).called(1);
      verifyNever(
        () => createLiquidToBitcoinSwapUsecase.execute(
          sendWalletId: any(named: 'sendWalletId'),
          amountSat: any(named: 'amountSat'),
          destination: any(named: 'destination'),
        ),
      );
      expect(cubit.state.chainSwap, isNull);
    });

    test('a fee or limits preflight failure never falls back', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltzWithExchangeFallback);
      stubFees(const Err(boltz.SwapsNetworkFailure()));
      cubit.setStateForTest(crossChainState());

      await cubit.handleChainSwap();

      expect(cubit.state.failure, isA<SendSwapCreationFailure>());
      expect(cubit.state.creatingSwap, isFalse);
      verifyNoExchangeQuote();
      verifyNever(
        () => createBitcoinToLiquidSwapUsecase.execute(
          sendWalletId: any(named: 'sendWalletId'),
          amountSat: any(named: 'amountSat'),
          destination: any(named: 'destination'),
        ),
      );
    });

    test('a Boltz refusal never falls back', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltzWithExchangeFallback);
      stubFees(fees);
      stubCreateChain(const Err(boltz.SwapsBoltzRejectedFailure()));
      cubit.setStateForTest(crossChainState());

      await cubit.handleChainSwap();

      expect(cubit.state.failure, isA<SendSwapCreationFailure>());
      verifyNoExchangeQuote();
    });

    test(
      'a destination on the other network is refused before Boltz',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        stubRoute(SwapRoute.boltz);
        cubit.setStateForTest(
          crossChainState(
            paymentRequest: const PaymentRequest.bip21(
              network: LiquidNetwork.testnet,
              uri: 'liquidtestnet:tlq1recipient?amount=0.0005',
              address: 'tlq1recipient',
              amountSat: 50000,
            ),
          ),
        );

        await cubit.handleChainSwap();

        expect(cubit.state.failure, isA<SendInvalidPaymentRequestFailure>());
        verifyNever(
          () => getSwapLimitsAndFeesUsecase.execute(
            boltz.SwapType.bitcoinToLiquid,
          ),
        );
      },
    );

    test('broadcast records the chain lockup on the swap', () async {
      final cubit = buildCubit();
      addTearDown(cubit.close);
      final funded = chainSwap(status: boltz.SwapStatus.paid);
      when(
        () => broadcastBitcoinTxUsecase.execute(
          'chain-signed',
          isPsbt: any(named: 'isPsbt'),
          network: any(named: 'network'),
          walletId: any(named: 'walletId'),
        ),
      ).thenAnswer((_) async => 'chain-txid');
      when(
        () => recordSwapLockupUsecase.execute(
          swapId: 'boltzChain01',
          txid: 'chain-txid',
          lockupFeeSat: 300,
        ),
      ).thenAnswer((_) async => Ok(funded));
      when(
        () => recordPendingLockup.execute(
          swapId: 'boltzChain01',
          signedTx: 'chain-signed',
        ),
      ).thenAnswer((_) async => Ok(chainSwap()));
      cubit.setStateForTest(
        crossChainState().copyWith(
          step: SendStep.sending,
          chainSwap: chainSwap(),
          signedBitcoinPsbt: 'chain-signed',
          bitcoinAbsoluteFeesSat: 300,
        ),
      );

      await cubit.broadcastTransaction();

      verify(
        () => recordSwapLockupUsecase.execute(
          swapId: 'boltzChain01',
          txid: 'chain-txid',
          lockupFeeSat: 300,
        ),
      ).called(1);
      expect(cubit.state.txId, 'chain-txid');
      expect(cubit.state.chainSwap?.status, boltz.SwapStatus.paid);
      expect(cubit.state.step, SendStep.success);
    });

    test('watched chain updates apply; other swaps are ignored', () async {
      final updates =
          StreamController<Result<boltz.Swap, boltz.SwapsFailure>>();
      addTearDown(updates.close);
      when(() => watchSwapUsecase.execute('boltzChain01'))
          .thenAnswer((_) => updates.stream);
      final cubit = buildCubit();
      addTearDown(cubit.close);
      stubRoute(SwapRoute.boltz);
      stubFees(fees);
      stubCreateChain(Ok(chainSwap()));
      cubit.setStateForTest(crossChainState());
      await cubit.handleChainSwap();

      updates.add(
        Ok(chainSwap(id: 'otherChain01', status: boltz.SwapStatus.completed)),
      );
      await pumpEventQueue();
      expect(cubit.state.chainSwap?.status, boltz.SwapStatus.pending);

      updates.add(Ok(chainSwap(status: boltz.SwapStatus.completed)));
      await pumpEventQueue();
      expect(cubit.state.chainSwap?.status, boltz.SwapStatus.completed);
    });
  });
  for (final environment in [
    NetworkEnv.mainnet,
    NetworkEnv.testnet,
    NetworkEnv.regtest,
  ]) {
    test(
      '${environment.name} Liquid to Bitcoin Send reaches Boltz with a concrete destination',
      () async {
        final cubit = buildCubit();
        addTearDown(cubit.close);
        final wallet = _liquidWallet(
          balanceSat: 1000000,
          network: LiquidNetwork.fromName(environment.name),
        );
        final destination = BitcoinNetwork.fromName(environment.name);
        when(() => getSendSwapRouteUsecase.execute())
            .thenAnswer((_) async => SwapRoute.boltz);
        // Stop at the first provider read: no signing, exchange or remote calls.
        when(
          () => getSwapLimitsAndFeesUsecase.execute(
            boltz.SwapType.liquidToBitcoin,
          ),
        ).thenAnswer(
          (_) async =>
              const Err(boltz.SwapsBoltzRejectedFailure('fixture-fees')),
        );
        cubit.setStateForTest(
          SendState(
            step: SendStep.address,
            sendType: SendType.bitcoin,
            selectedWallet: SendWalletBitcoin(wallet),
            paymentRequest: PaymentRequest.bip21(
              network: destination,
              uri: 'bitcoin:public-fixture',
              address: 'public-fixture',
              amountSat: 50000,
            ),
            amount: '50000',
            inputAmountCurrencyCode: 'sats',
            bitcoinFeesList: _feeOptions(),
            liquidFeesList: _feeOptions(),
          ),
        );
        await expectLater(cubit.handleChainSwap(), completes);
        verify(
          () => getSwapLimitsAndFeesUsecase.execute(
            boltz.SwapType.liquidToBitcoin,
          ),
        ).called(1);
        expect(cubit.state.failure, isA<SendSwapCreationFailure>());
        verifyZeroInteractions(createLiquidToBitcoinSwapUsecase);
        verifyZeroInteractions(getSendCrossChainQuoteUsecase);
      },
    );
  }
}

class _MockRetryPayjoinProposalUsecase extends Mock
    implements RetryPayjoinProposalUsecase {}
