import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/ark_demo.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show
        ArkAccountCopy,
        ArkAccountData,
        ArkAccountPage,
        ArkActivityCopy,
        ArkActivityData,
        ArkActivityGroupData,
        ArkActivityPage,
        ArkActivityRowData,
        ArkBoardAmountCopy,
        ArkBoardAmountData,
        ArkBoardAmountPage,
        ArkBoardData,
        ArkBoardPage,
        ArkBoardReviewData,
        ArkDetailsAmountHero,
        ArkExitChoiceData,
        ArkExitDetailsPage,
        ArkExitEstimateData,
        ArkExitRequestCopy,
        ArkExitRequestData,
        ArkExitRequestPage,
        ArkExitRowData,
        ArkExitStep,
        ArkExitStepState,
        ArkExitSteps,
        ArkExitStepsCopy,
        ArkExitTone,
        ArkExitsCopy,
        ArkExitsData,
        ArkExitsPage,
        ArkFiatEquivalent,
        ArkInformationCopy,
        ArkInformationData,
        ArkInformationPage,
        ArkInformationRowData,
        ArkInformationSectionData,
        ArkMovementDetailRowData,
        ArkMovementDetailsCopy,
        ArkMovementDetailsData,
        ArkMovementDetailsPage,
        ArkNextRoundCard,
        ArkOperationReviewCopy,
        ArkOperationReviewData,
        ArkOperationReviewPage,
        ArkPaymentCopy,
        ArkPaymentData,
        ArkPaymentPage,
        ArkPaymentPageStep,
        ArkReviewAddressRow,
        ArkReviewAmount,
        ArkReviewCopyRow,
        ArkReviewFeeRow,
        ArkReviewRow,
        ArkReviewTable,
        ArkSettingsCopy,
        ArkSettingsData,
        ArkSettingsPage,
        ArkUnavailableData,
        ArkUnavailablePage,
        ArkVtxoDetailRowData,
        ArkVtxoDetailTone,
        ArkVtxoDetailsCopy,
        ArkVtxoDetailsData,
        ArkVtxoDetailsPage,
        ArkVtxoFilterData,
        ArkVtxoRowData,
        ArkVtxoSummaryData,
        ArkVtxoTone,
        ArkVtxosCopy,
        ArkVtxosData,
        ArkVtxosFilterSheet,
        ArkVtxosPage;
import 'package:flutter/services.dart' show Clipboard;
import 'package:primitives/primitives.dart' show FormatAmount;

void _inert() {}

/// The Ark routes render from deterministic observations, never a native Ark
/// client or a real payment. Only fixture editing and navigation live here.
class ArkFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ArkFrame({super.key, required this.entry});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => ArkRouteFixture(entryId: entry.id),
  );
}

/// Route-local editing and selected rows, below the nested router.
class ArkRouteFixture extends StatefulWidget {
  final String entryId;

  const ArkRouteFixture({super.key, required this.entryId});

  @override
  State<ArkRouteFixture> createState() => _ArkRouteFixtureState();
}

class _ArkRouteFixtureState extends State<ArkRouteFixture> {
  static const _balance = '150,000 sats';
  static const _boardAvailable = 250000;
  static const _boardMinerFee = 500;
  static const _boardArkFee = 40;
  static const _paymentFee = 40;
  static const _renewalThresholdBlocks = 1008;
  static const _vtxoBlocksLeft = 288;
  static const _vtxoExpiryHeight = 720;
  static const _blocksPerDay = 144;
  static const _vtxo =
      '9f52dc08b371f4336f78a772bcf470ace23ae13404617ddcc0ade751a4074ef1:0';
  static const _vtxoDisplay = '9f52dc08…4ef1:0';
  static const _copied = 'Copied to clipboard';
  final _exitRefresh = GlobalKey<BullRefreshIndicatorState>();
  bool _selectedOnly = false;
  bool _selected = false;
  bool _boardReview = false;
  bool _boardQuoteInsufficient = false;
  int _boardEditingRevision = 0;
  bool _vtxoDetails = false;
  bool _exitDetails = false;
  int _filter = 0;
  String _amount = '';
  String _destination = '';
  String? _paymentFailure;
  ArkPaymentPageStep _paymentStep = ArkPaymentPageStep.address;

  @override
  Widget build(BuildContext context) => switch (widget.entryId) {
    'ark-root' => _settings(context),
    'ark-account' => _account(context),
    'ark-board' => _board(context),
    'ark-exit-request' => _exitRequest(context),
    'ark-exits' => PopScope(
      canPop: !_exitDetails,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _exitDetails) setState(() => _exitDetails = false);
      },
      child: _exitDetails ? _exitDetail(context) : _exits(context),
    ),
    'ark-info' => _info(context),
    'ark-pay' => _pay(context),
    'ark-review' => _review(context),
    'ark-vtxos' => PopScope(
      canPop: !_vtxoDetails,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _vtxoDetails) setState(() => _vtxoDetails = false);
      },
      child: _vtxos(context),
    ),
    'ark-claim-recovery' || 'ark-unavailable' => ArkUnavailablePage(
      data: const ArkUnavailableData(
        title: 'Ark',
        message: 'This Ark action is unavailable in this build.',
      ),
      onBack: () => AtlasLink.back(context),
    ),
    _ => throw StateError('No Ark fixture for ${widget.entryId}'),
  };

  Widget _settings(BuildContext context) => ArkSettingsPage(
    data: const ArkSettingsData(enabled: true, busy: false, failure: null),
    copy: const ArkSettingsCopy(
      title: 'Ark',
      settingsOffTitle: 'Ark is off',
      settingsOffBody:
          'Turn on Ark to send bitcoin instantly and with lower fees.',
      settingsWalletRow: 'Ark wallet',
      arkInfo: 'Ark info',
      vtxos: 'VTXOs',
      boardToArk: 'Board to Ark',
      exits: 'Emergency exit',
      backgroundNotice: 'Open Ark from time to time so your VTXOs are renewed before they expire.',
      unavailable: 'Ark is unavailable. Try again.',
      retry: 'Retry',
    ),
    nextRound: const ArkNextRoundCard(label: 'Next round', value: 'in 45 sec.'),
    onBack: () => AtlasLink.back(context),
    onRetry: () {},
    // This is an already admitted regtest fixture, not a consent flow.
    onToggle: (_) {},
    onAccount: () => AtlasLink.open(context, 'ark-account'),
    onInfo: () => AtlasLink.open(context, 'ark-info'),
    onVtxos: () => AtlasLink.open(context, 'ark-vtxos'),
    onBoard: () => AtlasLink.open(context, 'ark-board'),
    onExits: () => AtlasLink.open(context, 'ark-exits'),
  );

  Widget _account(BuildContext context) => ArkAccountPage(
    data: const ArkAccountData(
      enabled: true,
      hasSnapshot: true,
      loading: false,
      balance: '150,000',
      unit: 'SATS',
      qualifier: null,
      attention: null,
    ),
    copy: const ArkAccountCopy(
      receive: 'Receive',
      send: 'Send',
      title: 'Ark',
      walletArkSettings: 'Ark settings',
      vtxos: 'VTXOs',
      unavailable: 'Ark is unavailable. Try again.',
      tryAgain: 'Try again',
    ),
    activity: ArkActivityPage(
      data: const ArkActivityData(
        groups: [
          ArkActivityGroupData(
            label: 'Today',
            rows: [
              ArkActivityRowData(
                index: 0,
                amount: '+150,000 sats',
                kind: 'Board',
                status: '7:08 PM',
                semantics: '+150,000 sats, Board, Completed',
                failed: false,
                credit: true,
              ),
            ],
          ),
        ],
      ),
      copy: const ArkActivityCopy(
        empty: 'No transactions yet.',
        hint: 'Show details',
      ),
      onOpen: (_) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => ArkMovementDetailsPage(
            data: const ArkMovementDetailsData(
              incoming: true,
              failed: false,
              kind: 'Board',
              amount: '150,000',
              unit: 'SATS',
              rows: [
                ArkMovementDetailRowData(
                  label: 'To wallet',
                  displayValue: 'Ark',
                ),
                ArkMovementDetailRowData(
                  label: 'Status',
                  displayValue: 'Completed',
                ),
              ],
            ),
            copy: const ArkMovementDetailsCopy(
              movementDetailsTitle: 'Transaction details',
              copied: _copied,
            ),
            onClose: () => Navigator.pop(context),
          ),
        ),
      ),
    ),
    fiat: const (amount: '150.00', currencyCode: 'USD'),
    onBack: () => AtlasLink.back(context),
    onSend: () => AtlasLink.open(context, 'ark-pay'),
    onReceive: () => AtlasLink.open(context, 'ark-receive'),
    onVtxos: () => AtlasLink.open(context, 'ark-vtxos'),
    onSettings: () => AtlasLink.open(context, 'ark-root'),
    onRefresh: simulateAtlasRefresh,
    onRetry: () {},
  );

  Widget _board(BuildContext context) => _boardReview
      ? ArkBoardPage(
          data: ArkBoardData(
            title: 'Board to Ark',
            loadingLabel: 'Loading Ark…',
            busy: false,
            review: ArkBoardReviewData(
              amount: FormatAmount.satsApprox(_enteredSats - _boardArkFee),
              unit: 'sats',
              fiat: '~${demoArkFiat(_enteredSats - _boardArkFee)}',
              confirm: 'Confirm',
              failure: null,
            ),
          ),
          facts: [
            const ArkReviewRow(label: 'From', value: 'Secure Bitcoin'),
            const ArkReviewRow(label: 'To', value: 'Ark'),
            _reviewFees(
              '−${FormatAmount.sats(_boardMinerFee + _boardArkFee)}',
              const [
                (label: 'Network fees', value: '−$_boardMinerFee sats'),
                (label: 'Ark boarding fee', value: '−$_boardArkFee sats'),
              ],
            ),
            ArkReviewRow(
              label: 'Total debit',
              value: '−${FormatAmount.sats(_enteredSats + _boardMinerFee)}',
            ),
          ],
          onBack: () => AtlasLink.back(context),
          onConfirm: () {},
        )
      : ArkBoardAmountPage(
          key: ValueKey(_boardEditingRevision),
          data: ArkBoardAmountData(
            available: FormatAmount.sats(_boardAvailable),
            amount: _amount,
            amountError: switch (_enteredSats) {
              <= 0 when _amount.isNotEmpty => 'Enter a positive whole amount in sats within the Bitcoin supply limit.',
              _
                  when _enteredSats > _boardAvailable ||
                      _boardQuoteInsufficient =>
                'Insufficient funds, including fees.',
              _ => null,
            },
            minimumText: 'Minimum: 1,000 sats',
            minimumMissed: _enteredSats > 0 && _enteredSats < 1000,
            failure: null,
            busy: false,
            inputDisabled: false,
            unavailable: false,
          ),
          copy: const ArkBoardAmountCopy(
            continueAction: 'Continue',
            boardToArk: 'Board to Ark',
            boardIntro: 'Move bitcoin from your on-chain wallet into Ark.',
            availableOnchain: 'Available on-chain',
            amountToMove: 'Amount to move',
            satsUnit: 'sats',
            maxAmount: 'Max',
            nativeUnavailable: 'This Ark action is unavailable in this build.',
            loadingLabel: 'Loading Ark…',
          ),
          fiat: _enteredSats <= 0
              ? null
              : ArkFiatEquivalent(
                  value: demoArkFiat(_enteredSats),
                  color: null,
                  chip: false,
                ),
          onBack: () => AtlasLink.back(context),
          onContinue: _enteredSats < 1000 || _enteredSats > _boardAvailable
              ? null
              : _prepareBoard,
          onEdit: (amount) => setState(() {
            _amount = amount;
            _boardQuoteInsufficient = false;
          }),
        );

  int get _enteredSats => int.tryParse(_amount) ?? 0;

  void _prepareBoard() => setState(() {
    _boardQuoteInsufficient = _enteredSats + _boardMinerFee > _boardAvailable;
    _boardReview = !_boardQuoteInsufficient;
    if (_boardQuoteInsufficient) {
      _amount = '';
      _boardEditingRevision++;
    }
  });

  Widget _exitRequest(BuildContext context) {
    final hasSelection = !_selectedOnly || _selected;
    return ArkExitRequestPage(
      data: ArkExitRequestData(
        claim: false,
        ready: hasSelection,
        selectedOnly: _selectedOnly,
        consumed: false,
        ids: hasSelection ? const [_vtxo] : const [],
        value: hasSelection ? _balance : '0 sats',
        destination: '',
        maximum: '',
        eligible: [
          ArkExitChoiceData(
            id: _vtxo,
            amount: _balance,
            expiry: 'Expires in $_vtxoBlocksLeft blocks',
            selected: _selected,
          ),
        ],
        fees: ArkExitEstimateData(
          loading: false,
          failure: null,
          total: hasSelection ? '1,200 sats' : null,
          breakdown: hasSelection
              ? (broadcast: '800 sats', claim: '400 sats', net: '149,600 sats')
              : null,
        ),
      ),
      copy: ArkExitRequestCopy(
        exitChooseAtLeastOne: 'Choose at least one VTXO.',
        exitAllEligible: 'All eligible VTXOs',
        exitSelected: 'Selected VTXOs',
        exitSendFundsTo: 'Send funds to',
        exitBitcoinAddress: 'Bitcoin address',
        claimDestination: 'On-chain return address',
        exitFeesTitle: 'Fees',
        exitFeesAfterReview: 'Actual fees and reserve exposure are available in the native review.',
        exitMaximumClaimFee: 'Maximum claim fee (sats)',
        exitChooseVtxos: 'Choose VTXOs',
        exitClearAll: 'Clear all',
        exitSelectAll: 'Select all',
        exitEstimatedTotalFees: 'Estimated total fees',
        exitBroadcastFees: 'Network fees',
        exitBroadcastFeesNote:
            'Paid from Secure Bitcoin as the exit moves forward.',
        exitClaimFee: 'Claim fee',
        exitClaimFeeNote: 'Deducted from the recovered funds.',
        exitEstimatedToReceive: 'Estimated to receive',
        exitFeesEstimateNote: 'Fees are estimated from current network fees and may change as the exit moves forward. You choose where the funds go on the next step.',
        confirm: 'Review exit',
        title: 'New emergency exit',
        intro:
            'Choose whether to exit all eligible VTXOs or only specific ones.',
        count: _selectedOnly ? 'Selected VTXOs' : 'Available VTXOs',
        value: _selectedOnly ? 'Selected value' : 'Available value',
        loadingLabel: 'Loading Ark…',
      ),
      onBack: () => AtlasLink.back(context),
      // Starting an emergency exit opens a native-quote-backed sheet in the
      // app, not the standalone operation review route.
      onContinue: () {},
      onSelectMode: (value) => setState(() => _selectedOnly = value),
      onSelectAll: (value) => setState(() => _selected = value),
      onSelectVtxo: (_, value) => setState(() => _selected = value),
      onDestination: (_) {},
      onMaximum: (_) {},
    );
  }

  static const _exitCopy = ArkExitStepsCopy(
    exitStepDoneSemantics: 'Done',
    exitStepCurrentSemantics: 'In progress',
    exitStepUpcomingSemantics: 'Not started',
  );

  Widget _exits(BuildContext context) => ArkExitsPage(
    data: const ArkExitsData(
      online: true,
      empty: false,
      available: true,
      notes: [],
      waiting: null,
      rows: [
        ArkExitRowData(
          id: '85cf7412dbe356273a1f0698c42cc99d3327d7ff7e90c64663bfa1673f0752ad:0',
          amount: '25,000 sats',
          status: 'Pending',
          semantics: '25,000 sats, Pending. Show details',
          countLabel: '1 VTXO',
          tone: ArkExitTone.warning,
        ),
      ],
    ),
    copy: const ArkExitsCopy(
      startEmergencyExit: 'Start emergency exit',
      exits: 'Emergency exit',
      exitListTitle: 'Emergency exits',
      noEmergencyExits: 'No emergency exits',
      noEmergencyExitsBody: 'You haven’t started an emergency exit. Exits you start will show up here.',
      emergencyOnlyTitle: 'For emergency use only',
      emergencyOnlyBody: 'Use an emergency exit only if the Ark server is down or not responding.',
      emergencySendInstead: 'When Ark is working, just send to an on-chain address from your Ark balance.',
      exitServerOnline: 'Ark server is online',
      exitServerOffline: 'Ark server is offline',
      exitSendOnChain: 'Send on-chain',
      exitDone: 'Done',
      claimTxid: 'Claim transaction',
      copyLabel: 'Copy',
      copied: _copied,
      steps: _exitCopy,
    ),
    detail: null,
    onBack: () => AtlasLink.back(context),
    onNewExit: () => AtlasLink.open(context, 'ark-exit-request'),
    onSendOnChain: () => AtlasLink.open(context, 'ark-pay'),
    onRefresh: simulateAtlasRefresh,
    onDetails: (_) => setState(() => _exitDetails = true),
  );

  Widget _exitDetail(BuildContext context) => ArkExitDetailsPage(
    title: 'Emergency exit',
    amount: const ArkDetailsAmountHero(
      amount: '25,000',
      unit: 'SATS',
      sign: BullAmountSign.debit,
      fiat: null,
    ),
    rows: const [ArkReviewRow(label: 'Status', value: 'Pending')],
    explanation: null,
    failed: false,
    steps: const ArkExitSteps(
      copy: _exitCopy,
      steps: [
        ArkExitStep(
          title: 'Exit started',
          detail: 'These VTXOs can no longer be used for Ark payments.',
          state: ArkExitStepState.done,
        ),
        ArkExitStep(
          title: 'Unrolling exit transactions',
          detail: 'The app broadcasts the next transactions by itself while it’s open. Keep it open until this step is done.',
          state: ArkExitStepState.current,
        ),
        ArkExitStep(
          title: 'Exit delay',
          detail: 'Starts after the last exit transaction confirms.',
          state: ArkExitStepState.upcoming,
        ),
        ArkExitStep(
          title: 'Claim',
          detail: 'After the exit delay, the app claims the funds to the wallet you chose.',
          state: ArkExitStepState.upcoming,
        ),
      ],
    ),
    doneLabel: 'Done',
    onBack: () => setState(() => _exitDetails = false),
    onRefresh: simulateAtlasRefresh,
    refreshKey: _exitRefresh,
  );

  Widget _info(BuildContext context) => ArkInformationPage(
    data: ArkInformationData(
      sections: [
        const ArkInformationSectionData(
          title: 'Ark server',
          rows: [
            ArkInformationRowData(
              label: 'Ark server',
              displayValue: 'ark.regtest.example.invalid',
              copyValue: 'https://ark.regtest.example.invalid',
            ),
          ],
        ),
        const ArkInformationSectionData(
          title: 'Blockchain data',
          footer: 'Ark connects directly without Tor. The configured Ark and Esplora providers can see your IP and wallet queries. The fallback is used only if the primary cannot be reached and has the same privacy exposure.',
          rows: [
            ArkInformationRowData(
              label: 'Primary Esplora',
              displayValue: 'esplora.regtest.example.invalid',
              copyValue: 'https://esplora.regtest.example.invalid',
            ),
          ],
        ),
        const ArkInformationSectionData(
          title: 'Keys',
          rows: [
            ArkInformationRowData(
              label: 'Server public key',
              displayValue: '0279be…f81798',
              copyValue: '0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798',
            ),
          ],
        ),
        const ArkInformationSectionData(
          title: 'Boarding limits',
          rows: [
            ArkInformationRowData(
              label: 'Minimum board amount',
              displayValue: '1,000 sats',
            ),
            ArkInformationRowData(
              label: 'Maximum VTXO amount',
              displayValue: 'No limit',
            ),
            ArkInformationRowData(
              label: 'Required confirmations',
              displayValue: '1',
            ),
          ],
        ),
        ArkInformationSectionData(
          title: 'Timing',
          rows: [
            const ArkInformationRowData(
              label: 'VTXO lifetime',
              displayValue: '4,320 blocks (~30 days)',
            ),
            const ArkInformationRowData(
              label: 'Round interval',
              displayValue: '60 sec (1 min)',
            ),
            ArkInformationRowData(
              label: 'Auto-renew before expiry',
              displayValue:
                  '${FormatAmount.satsApprox(_renewalThresholdBlocks)} blocks (~${_renewalThresholdBlocks ~/ _blocksPerDay} days)',
            ),
          ],
        ),
      ],
    ),
    copy: const ArkInformationCopy(
      arkInfo: 'Ark info',
      backgroundNotice: 'Open Ark from time to time so your VTXOs are renewed before they expire.',
      copyLabel: 'Copy',
      copied: 'Copied to clipboard',
    ),
    onBack: () => AtlasLink.back(context),
  );

  Widget _pay(BuildContext context) => PopScope(
    canPop: _paymentStep == ArkPaymentPageStep.address,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _backPayment(context);
    },
    child: ArkPaymentPage(
      data: ArkPaymentData(
        step: _paymentStep,
        editable: _paymentStep != ArkPaymentPageStep.review,
        unavailable: false,
        scanFailed: false,
        failure: _paymentFailure,
        amount: _amount,
        destination: _destination,
        balance: _balance,
      ),
      copy: const ArkPaymentCopy(
        send: 'Send',
        continueAction: 'Continue',
        confirm: 'Confirm',
        unavailable: 'Ark is unavailable. Try again.',
        retry: 'Retry',
        recipientAddress: 'Recipient\'s address',
        paymentAddressHint: 'Paste a payment address or invoice',
        paymentPaste: 'Paste',
        paymentScan: 'Scan',
        paymentClear: 'Clear',
        cameraUnavailable:
            'Camera is unavailable. Enter the recipient\'s address.',
        title: 'Ark',
        satsUnit: 'sats',
        amountLabel: 'Amount',
        walletLabel: 'Wallet:',
        balanceLabel: 'Balance:',
        maxAmount: 'Max',
        maxPaymentUnavailable: 'Max requires a current payment fee quote.',
        loadingLabel: 'Loading Ark…',
      ),
      fiat: _enteredSats <= 0
          ? null
          : ArkFiatEquivalent(
              value: '~${demoArkFiat(_enteredSats)}',
              color: null,
              chip: false,
            ),
      review: _paymentStep == ArkPaymentPageStep.review
          ? _paymentReview(_enteredSats, _destination)
          : const [],
      onBack: () => _backPayment(context),
      onRetry: () => setState(() => _paymentFailure = null),
      onPaste: () async {
        final text = (await Clipboard.getData('text/plain'))?.text;
        if (mounted && text != null) _editDestination(text);
      },
      onScan: () {},
      onAddress: _editDestination,
      onAmount: (value) => setState(() {
        _amount = value;
        _paymentFailure = null;
      }),
      onContinue: switch (_paymentStep) {
        ArkPaymentPageStep.address =>
          _destination.trim().isEmpty
              ? null
              : () => setState(() => _paymentStep = ArkPaymentPageStep.amount),
        ArkPaymentPageStep.amount => _amount.isEmpty ? null : _preparePayment,
        ArkPaymentPageStep.review => () {},
        ArkPaymentPageStep.submitting => null,
      },
    ),
  );

  void _editDestination(String text) => setState(() {
    _destination = text;
    _paymentFailure = null;
  });

  void _preparePayment() => setState(() {
    final destination = _destination.trim();
    final amount = _enteredSats;
    if (amount <= 0 ||
        (destination == demoArkAddress && amount < demoArkMinimumNet) ||
        amount + _paymentFee > 150000 ||
        (destination != demoArkAddress &&
            destination != demoArkInvoice(amount))) {
      _paymentFailure = 'Check the destination and amount.';
      return;
    }
    _destination = destination;
    _paymentFailure = null;
    _paymentStep = ArkPaymentPageStep.review;
  });

  void _backPayment(BuildContext context) {
    switch (_paymentStep) {
      case ArkPaymentPageStep.address || ArkPaymentPageStep.submitting:
        AtlasLink.back(context);
      case ArkPaymentPageStep.amount:
        setState(() {
          _paymentStep = ArkPaymentPageStep.address;
          _paymentFailure = null;
        });
      case ArkPaymentPageStep.review:
        setState(() => _paymentStep = ArkPaymentPageStep.amount);
    }
  }

  Widget _review(BuildContext context) => ArkOperationReviewPage(
    data: const ArkOperationReviewData(
      loading: false,
      unavailable: false,
      canConfirm: true,
      failure: null,
      rows: [],
    ),
    copy: const ArkOperationReviewCopy(
      confirm: 'Confirm',
      title: 'Send',
      review: 'Review',
      unavailable: 'Ark is unavailable. Try again.',
      loadingLabel: 'Loading Ark…',
    ),
    // The internal transfer opens Ark's payment review, not a renewal quote.
    header: _paymentReview(25000, demoArkBitcoinAddress),
    onBack: () => AtlasLink.back(context),
    onRetry: null,
    onConfirm: () {},
  );

  List<Widget> _paymentReview(int net, String destination) => [
    ArkReviewAmount(
      amount: FormatAmount.satsApprox(net),
      unit: 'sats',
      sign: BullAmountSign.debit,
      fiat: '~${demoArkFiat(net)}',
    ),
    ArkReviewTable(
      items: [
        const ArkReviewRow(label: 'From', value: 'Ark'),
        if (destination.startsWith('lnbcrt'))
          ArkReviewCopyRow(
            label: 'To',
            value: destination,
            copiedMessage: _copied,
          )
        else
          ArkReviewAddressRow(
            label: 'To',
            address: destination,
            copyLabel: 'Copy',
            copiedMessage: _copied,
            shareLabel: 'Share',
            onShare: () {},
          ),
        _reviewFees('−$_paymentFee sats', const [
          (label: 'Network fees', value: '−$_paymentFee sats'),
        ], explanation: 'Fee amounts shown are for this payment.'),
        ArkReviewRow(
          label: 'Total debit',
          value: '−${FormatAmount.sats(net + _paymentFee)}',
        ),
      ],
    ),
  ];

  Widget _reviewFees(
    String value,
    List<({String label, String value})> lines, {
    String explanation = '',
  }) => ArkReviewFeeRow(
    label: 'Fees',
    value: value,
    total: value,
    title: 'Fee details',
    totalLabel: 'Total fees',
    lines: lines,
    explanation: explanation,
  );

  Widget _vtxos(BuildContext context) => ArkVtxosPage(
    data: ArkVtxosData(
      warning: null,
      emptyLabel: null,
      noneLabel: const [
        'No VTXOs.',
        'No active VTXOs.',
        'Nothing is expiring soon.',
        'No expired VTXOs.',
        'No locked VTXOs.',
      ][_filter],
      filters: [
        for (final (index, label) in [
          'All 1',
          'Active 0',
          'Expiring 1',
          'Expired 0',
          'Locked 0',
        ].indexed)
          ArkVtxoFilterData(
            index: index,
            label: label,
            selected: index == _filter,
          ),
      ],
      summary: const ArkVtxoSummaryData(
        total: _balance,
        detail: '1 VTXO · Next expiry in ~2 days',
      ),
      rows: [
        if (_filter == 0 || _filter == 2)
          const ArkVtxoRowData(
            id: _vtxo,
            amount: _balance,
            status: 'Expiring · in ~2 days',
            semantics: '150,000 sats, Expiring · in ~2 days. Show details',
            tone: ArkVtxoTone.expiring,
          ),
      ],
    ),
    copy: const ArkVtxosCopy(
      vtxosTotalInArk: 'Total in Ark',
      vtxosEmptyBody: 'Bitcoin you receive shows up here.',
      vtxosBoardToArk: 'Board to Ark',
      vtxos: 'VTXOs',
      filterTooltip: 'Filter',
    ),
    details: _vtxoDetails
        ? ArkVtxoDetailsPage(
            data: const ArkVtxoDetailsData(
              amount: _balance,
              headline: 'Expiring',
              warning: null,
              note:
                  'Less than $_renewalThresholdBlocks blocks left. Renew now so this VTXO does not expire.',
              noteWarning: true,
              canRenew: true,
              tone: ArkVtxoDetailTone.expiring,
              rows: [
                ArkVtxoDetailRowData(label: 'State', displayValue: 'Spendable'),
                ArkVtxoDetailRowData(
                  label: 'Expires',
                  displayValue: 'Block $_vtxoExpiryHeight',
                ),
                ArkVtxoDetailRowData(
                  label: 'Blocks left',
                  displayValue: '$_vtxoBlocksLeft (~2 days)',
                ),
                ArkVtxoDetailRowData(
                  label: 'VTXO ID',
                  displayValue: _vtxoDisplay,
                  copyValue: _vtxo,
                  copiedMessage: 'VTXO ID copied',
                  copyLabel: 'Copy',
                  shareLabel: 'Share',
                  onShare: _inert,
                ),
                ArkVtxoDetailRowData(
                  label: 'Anchor point',
                  displayValue: _vtxoDisplay,
                  copyValue: _vtxo,
                  copiedMessage: 'Anchor point copied',
                  copyLabel: 'Copy',
                  shareLabel: 'Share',
                  onShare: _inert,
                  explorerLabel: 'View in explorer',
                  onExplorer: _inert,
                ),
              ],
            ),
            copy: const ArkVtxoDetailsCopy(
              vtxoDetails: 'VTXO details',
              vtxosRenew: 'Renew',
            ),
            onBack: () => setState(() => _vtxoDetails = false),
            onRenew: () {},
          )
        : null,
    onBack: () => AtlasLink.back(context),
    onBoard: () => AtlasLink.open(context, 'ark-board'),
    onOpenFilters: () => ArkVtxosFilterSheet.show(
      context,
      title: 'Filter',
      filters: [
        for (final (index, label) in const [
          'All 1',
          'Active 0',
          'Expiring 1',
          'Expired 0',
          'Locked 0',
        ].indexed)
          ArkVtxoFilterData(
            index: index,
            label: label,
            selected: index == _filter,
          ),
      ],
      onSelected: (index) => setState(() => _filter = index),
    ),
    onOpen: (_) => setState(() => _vtxoDetails = true),
  );
}
