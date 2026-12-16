import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The Ark routes render from deterministic observations, never a native Ark
/// client or a real payment. Only fixture editing and navigation live here.
class ArkFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ArkFrame({super.key, required this.entry});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => _ArkFixture(id: entry.id),
  );
}

class _ArkFixture extends StatefulWidget {
  final String id;
  const _ArkFixture({required this.id});

  @override
  State<_ArkFixture> createState() => _ArkFixtureState();
}

class _ArkFixtureState extends State<_ArkFixture> {
  static const _balance = '150,000 sats';
  static const _address = 'atlas-ark-demo-address';
  final _amountController = TextEditingController();
  bool _enabled = true;
  bool _lightning = false;
  bool _invoice = false;
  bool _selectedOnly = false;
  bool _selected = false;
  bool _boardReview = false;
  bool _vtxoDetails = false;
  bool _exitDetails = false;
  int _filter = 0;
  String _amount = '';
  String _destination = '';
  ArkPaymentPageStep _paymentStep = ArkPaymentPageStep.address;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _open(String id) => AtlasLink.open(context, id);
  void _back() => AtlasLink.back(context);
  void _demo() => BullSnackBar.show(context, message: 'Atlas fixture only');

  @override
  Widget build(BuildContext context) => switch (widget.id) {
    'ark-root' => _settings(),
    'ark-account' => _account(),
    'ark-board' => _board(),
    'ark-exit-request' => _exitRequest(),
    'ark-exits' => _exits(),
    'ark-info' => _info(),
    'ark-pay' => _pay(),
    'ark-receive' => _receive(),
    'ark-review' => _review(),
    'ark-vtxos' => _vtxos(),
    'ark-claim-recovery' => _claimRecovery(),
    'ark-unavailable' => ArkUnavailablePage(
      data: const ArkUnavailableData(
        title: 'Ark',
        message: 'This Ark action is unavailable in this build.',
      ),
      onBack: _back,
    ),
    _ => throw StateError('No Ark fixture for ${widget.id}'),
  };

  Widget _claimRecovery() => ArkClaimRecoveryPage(
    data: ArkClaimRecoveryData(
      rows: [
        const BullDetailsTableItem(
          label: 'Claim transaction ID',
          mutedLabel: true,
          displayWidget: BullCopyValue(
            value: 'atlas-claim-txid-01',
            copiedMessage: 'Copied',
            textAlign: TextAlign.end,
          ),
        ),
        const BullDetailsTableItem(
          label: 'On-chain return address',
          mutedLabel: true,
          displayWidget: BullCopyValue(
            value: 'atlas-onchain-return-address',
            copiedMessage: 'Copied',
            textAlign: TextAlign.end,
          ),
        ),
        _reviewFees('−400 sats'),
        const BullDetailsTableItem(
          label: 'Actual VTXOs',
          displayValue: '1',
          mutedLabel: true,
        ),
        const BullDetailsTableItem(
          label: 'Skipped VTXOs',
          displayValue: '0',
          mutedLabel: true,
        ),
      ],
      loading: false,
      failure: null,
      outcome: null,
    ),
    copy: const ArkClaimRecoveryCopy(
      signedClaimRecovery: 'Signed claim recovery',
      reannounceSignedClaim: 'Reannounce signed claim',
      refresh: 'Refresh',
      loadingLabel: 'Loading Ark…',
    ),
    hero: const BullAmountHero(
      amount: '148,800',
      unit: 'sats',
      sign: BullAmountSign.credit,
      status: 'Net in sats',
    ),
    onBack: _back,
    onRefresh: _demo,
    onConfirm: _demo,
  );

  Widget _settings() => ArkSettingsPage(
    data: ArkSettingsData(enabled: _enabled, busy: false, failure: null),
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
    nextRound: const ArkNextRoundCard(label: 'Next round', value: 'in 3 min.'),
    onBack: _back,
    onRetry: _demo,
    onToggle: (value) => setState(() => _enabled = value),
    onAccount: () => _open('ark-account'),
    onInfo: () => _open('ark-info'),
    onVtxos: () => _open('ark-vtxos'),
    onBoard: () => _open('ark-board'),
    onExits: () => _open('ark-exits'),
  );

  Widget _account() => ArkAccountPage(
    data: const ArkAccountData(
      enabled: true,
      hasSnapshot: true,
      loading: false,
      balance: _balance,
      qualifier: null,
      attention: null,
    ),
    copy: const ArkAccountCopy(
      receive: 'Receive',
      send: 'Send',
      title: 'Ark',
      walletArkSettings: 'Ark settings',
      refresh: 'Refresh',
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
                amount: _balance,
                kind: 'Board',
                status: '2 hours ago',
                semantics: '150,000 sats, Board, Confirmed',
                icon: BullIcons.arrowDownward,
                tone: ArkActivityTone.settled,
              ),
            ],
          ),
        ],
      ),
      copy: const ArkActivityCopy(
        empty: 'No transactions yet.',
        hint: 'Show details',
        badge: 'Ark',
      ),
      onOpen: (_) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => ArkMovementDetailsPage(
            data: const ArkMovementDetailsData(
              incoming: true,
              failed: false,
              kind: 'Board',
              amount: _balance,
              rows: [
                ArkMovementDetailRowData(
                  label: 'To wallet',
                  displayValue: 'Ark',
                ),
                ArkMovementDetailRowData(
                  label: 'Status',
                  displayValue: 'Confirmed',
                ),
              ],
            ),
            copy: const ArkMovementDetailsCopy(
              movementDetailsTitle: 'Transaction details',
              copied: 'Copied',
            ),
            onClose: () => Navigator.pop(context),
          ),
        ),
      ),
    ),
    fiat: const BullText(r'≈ $105.00', role: BullTextRole.caption),
    walletBackground: null,
    onBack: _back,
    onSend: () => _open('ark-pay'),
    onReceive: () => _open('ark-receive'),
    onVtxos: () => _open('ark-vtxos'),
    onSettings: () => _open('ark-root'),
    onRefresh: () async => _demo(),
    onRetry: _demo,
  );

  Widget _board() => _boardReview
      ? ArkBoardPage(
          data: ArkBoardData(
            title: 'Board to Ark',
            loadingLabel: 'Loading Ark…',
            busy: false,
            review: ArkBoardReviewData(
              amount: _amount,
              unit: 'sats',
              confirm: 'Confirm',
              failure: null,
            ),
          ),
          facts: [
            const BullDetailsTableItem(
              label: 'From',
              displayValue: 'Secure Bitcoin',
              mutedLabel: true,
            ),
            const BullDetailsTableItem(
              label: 'To',
              displayValue: 'Ark',
              mutedLabel: true,
            ),
            _reviewFees('−540 sats'),
            if (int.tryParse(_amount) case final amount?)
              BullDetailsTableItem(
                label: 'Total debit',
                displayValue: '−${amount + 540} sats',
                mutedLabel: true,
              ),
          ],
          onBack: () => setState(() => _boardReview = false),
          onConfirm: _demo,
        )
      : ArkBoardAmountPage(
          data: ArkBoardAmountData(
            available: '250,000 sats',
            amount: _amount,
            amountError: null,
            minimumText: 'Minimum: 1,000 sats',
            minimumMissed: false,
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
          ),
          fiat: null,
          onBack: _back,
          onContinue: _amount.isEmpty
              ? null
              : () => setState(() => _boardReview = true),
          onEdit: (amount) => setState(() => _amount = amount),
        );

  Widget _exitRequest() {
    final hasSelection = !_selectedOnly || _selected;
    return ArkExitRequestPage(
      data: ArkExitRequestData(
        claim: false,
        ready: hasSelection,
        selectedOnly: _selectedOnly,
        consumed: false,
        ids: hasSelection ? const ['atlas-vtxo-01'] : const [],
        value: hasSelection ? _balance : '0 sats',
        destination: '',
        maximum: '',
        eligible: [
          ArkExitChoiceData(
            id: 'atlas-vtxo-01',
            amount: _balance,
            expiry: 'Expires in 216 blocks',
            selected: _selected,
          ),
        ],
        fees: ArkExitEstimateData(
          loading: false,
          failure: null,
          total: hasSelection ? '1,200 sats' : null,
          breakdown: hasSelection
              ? (broadcast: '800 sats', claim: '400 sats', net: '148,800 sats')
              : null,
        ),
      ),
      copy: const ArkExitRequestCopy(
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
        count: 'Available VTXOs',
        value: 'Available value',
      ),
      onBack: _back,
      // Starting an emergency exit opens a native-quote-backed sheet in the
      // app, not the standalone operation review route.
      onContinue: _demo,
      onSelectMode: (value) => setState(() => _selectedOnly = value),
      onSelectAll: (value) => setState(() => _selected = value),
      onSelectVtxo: (_, value) => setState(() => _selected = value),
      onDestination: (_) {},
      onMaximum: (_) {},
    );
  }

  Widget _exits() => ArkExitsPage(
    data: const ArkExitsData(
      online: true,
      empty: false,
      available: true,
      notes: [],
      waiting: null,
      rows: [
        ArkExitRowData(
          id: 'atlas-exit-01',
          amount: '25,000 sats',
          status: 'Pending',
          semantics: '25,000 sats, Pending',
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
      refresh: 'Refresh',
      exitDone: 'Done',
      claimTxid: 'Claim transaction ID',
      copied: 'Copied',
      steps: ArkExitStepsCopy(
        exitStepDoneSemantics: 'Done',
        exitStepCurrentSemantics: 'Current',
        exitStepUpcomingSemantics: 'Upcoming',
      ),
    ),
    detail: _exitDetails
        ? const ArkExitDetailData(
            amount: '25,000 sats',
            status: 'Pending',
            tone: ArkExitTone.warning,
            stale: null,
            waiting: null,
            unavailable: 'Exit details are unavailable.',
            claimTxid: null,
            steps: [
              ArkExitStep(
                title: 'Started',
                detail: 'Exit requested',
                state: ArkExitStepState.done,
              ),
              ArkExitStep(
                title: 'Broadcast',
                detail: 'Waiting for confirmation',
                state: ArkExitStepState.current,
              ),
              ArkExitStep(
                title: 'Wait',
                detail: 'Delay has not started',
                state: ArkExitStepState.upcoming,
              ),
              ArkExitStep(
                title: 'Claim',
                detail: 'Not yet claimable',
                state: ArkExitStepState.upcoming,
              ),
            ],
          )
        : null,
    onBack: _exitDetails ? () => setState(() => _exitDetails = false) : _back,
    onNewExit: () => _open('ark-exit-request'),
    onSendOnChain: () => _open('ark-pay'),
    onRefresh: () async => _demo(),
    onDetails: (_) => setState(() => _exitDetails = true),
  );

  Widget _info() => ArkInformationPage(
    data: const ArkInformationData(
      sections: [
        ArkInformationSectionData(
          title: 'Ark server',
          rows: [
            ArkInformationRowData(
              label: 'Ark server',
              displayValue: 'ark.example',
              copyValue: 'https://ark.example',
            ),
          ],
        ),
        ArkInformationSectionData(
          title: 'Chain sources',
          rows: [
            ArkInformationRowData(
              label: 'Primary chain source',
              displayValue: 'explorer.example',
              copyValue: 'https://explorer.example',
            ),
          ],
        ),
        ArkInformationSectionData(
          title: 'Keys',
          rows: [
            ArkInformationRowData(
              label: 'Server public key',
              displayValue: '02a8bd…691ff2',
            ),
          ],
        ),
        ArkInformationSectionData(
          title: 'Limits',
          rows: [
            ArkInformationRowData(
              label: 'Minimum board',
              displayValue: '1,000 sats',
            ),
            ArkInformationRowData(
              label: 'Maximum VTXO',
              displayValue: 'No limit',
            ),
            ArkInformationRowData(
              label: 'Required confirmations',
              displayValue: '6',
            ),
          ],
        ),
        ArkInformationSectionData(
          title: 'Timing',
          rows: [
            ArkInformationRowData(
              label: 'VTXO lifetime',
              displayValue: '4,320 blocks (~30 days)',
            ),
            ArkInformationRowData(
              label: 'Round interval',
              displayValue: '60 seconds (1 minute)',
            ),
            ArkInformationRowData(
              label: 'Automatic renewal',
              displayValue: '144 blocks (~1 day)',
            ),
          ],
        ),
      ],
    ),
    copy: const ArkInformationCopy(
      arkInfo: 'Ark info',
      backgroundNotice: 'Open Ark from time to time so your VTXOs are renewed before they expire.',
      copied: 'Copied to clipboard',
    ),
    onBack: _back,
  );

  Widget _pay() => ArkPaymentPage(
    data: ArkPaymentData(
      step: _paymentStep,
      editable: true,
      unavailable: false,
      scanFailed: false,
      failure: null,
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
    fiat: null,
    review: [
      BullAmountHero(amount: _amount, unit: 'sats', sign: BullAmountSign.debit),
      const Gap(BullSpacing.lg),
      BullDetailsTable(
        framed: false,
        items: [
          const BullDetailsTableItem(
            label: 'From',
            displayValue: 'Ark',
            mutedLabel: true,
          ),
          BullDetailsTableItem(
            label: 'To',
            displayValue: bullShortIdentifier(_destination),
            mutedLabel: true,
          ),
          _reviewFees('−40 sats'),
          if (int.tryParse(_amount) case final amount?)
            BullDetailsTableItem(
              label: 'Total debit',
              displayValue: '−${amount + 40} sats',
              mutedLabel: true,
            ),
        ],
      ),
    ],
    onBack: () {
      switch (_paymentStep) {
        case ArkPaymentPageStep.address:
          _back();
        case ArkPaymentPageStep.amount:
          setState(() => _paymentStep = ArkPaymentPageStep.address);
        case ArkPaymentPageStep.review:
          setState(() => _paymentStep = ArkPaymentPageStep.amount);
        case ArkPaymentPageStep.submitting:
          _back();
      }
    },
    onRetry: _demo,
    onPaste: () => setState(() => _destination = _address),
    onScan: _demo,
    onAddress: (value) => setState(() => _destination = value),
    onAmount: (value) => setState(() => _amount = value),
    onContinue: switch (_paymentStep) {
      ArkPaymentPageStep.address =>
        _destination.isEmpty
            ? null
            : () => setState(() => _paymentStep = ArkPaymentPageStep.amount),
      ArkPaymentPageStep.amount =>
        _amount.isEmpty
            ? null
            : () => setState(() => _paymentStep = ArkPaymentPageStep.review),
      ArkPaymentPageStep.review => _demo,
      ArkPaymentPageStep.submitting => null,
    },
  );

  Widget _receive() => ArkReceivePage(
    data: ArkReceiveData(
      lightning: _lightning,
      loading: false,
      failure: null,
      destination: !_lightning
          ? _address
          : _invoice
          ? 'atlas-lightning-demo-invoice'
          : null,
      destinationLabel: _lightning ? 'Invoice' : 'Address',
      qrLabel: _lightning ? 'Lightning invoice' : 'Ark address',
    ),
    copy: const ArkReceiveCopy(
      receive: 'Receive',
      receiveTabArk: 'Ark',
      receiveTabLightning: 'Lightning',
      amountLabel: 'Amount',
      unavailable: 'Ark is unavailable. Try again.',
      generate: 'Create request',
    ),
    amountInput: BullAmountInput(
      canonicalUnit: BitcoinUnit.sats,
      amountController: _amountController,
      framed: true,
      onEntryChanged: (entry) =>
          setState(() => _amount = entry.sats?.toString() ?? ''),
    ),
    facts: null,
    onBack: _back,
    onSelect: (value) => setState(() => _lightning = value),
    onCopy: (_) => _demo(),
    onGenerate: _amount.isEmpty ? null : () => setState(() => _invoice = true),
  );

  Widget _review() => ArkOperationReviewPage(
    data: ArkOperationReviewData(
      loading: false,
      unavailable: false,
      canConfirm: true,
      failure: null,
      rows: [
        const BullDetailsTableItem(
          label: 'Amount',
          displayValue: '−150,000 sats',
          mutedLabel: true,
        ),
        _reviewFees('−1,200 sats'),
        const BullDetailsTableItem(
          label: 'ID',
          mutedLabel: true,
          displayWidget: BullCopyValue(
            value: 'atlas-vtxo-01',
            copiedMessage: 'Copied',
            textAlign: TextAlign.end,
          ),
        ),
      ],
    ),
    copy: const ArkOperationReviewCopy(
      confirm: 'Confirm',
      title: 'Review',
      review: 'Review',
      unavailable: 'Ark is unavailable. Try again.',
      loadingLabel: 'Loading Ark…',
    ),
    header: const [
      BullAmountHero(
        amount: '148,800',
        unit: 'sats',
        sign: BullAmountSign.credit,
        status: 'Net amount',
      ),
      Gap(BullSpacing.lg),
    ],
    onBack: _back,
    onRetry: null,
    onConfirm: _demo,
  );

  Widget _reviewFees(String value) => BullDetailsTableItem(
    label: 'Fees',
    mutedLabel: true,
    displayWidget: BullTextLink(
      text: value,
      textAlign: TextAlign.end,
      semanticsLabel: 'Fees: $value',
      onTap: () => BullBottomSheet.show<void>(
        context: context,
        child: BullFeeSheet(
          title: 'Fee details',
          rows: [BullFeeLine(label: 'Network fees', value: value)],
          total: BullFeeLine(label: 'Total fees', value: value),
          explanation: '',
        ),
      ),
    ),
  );

  Widget _vtxos() => ArkVtxosPage(
    data: ArkVtxosData(
      warning: null,
      emptyLabel: null,
      noneLabel: 'No VTXOs in this category',
      filters: [
        for (final (index, label) in [
          'All (1)',
          'Active (1)',
          'Expiring (0)',
          'Expired (0)',
          'Locked (0)',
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
        if (_filter < 2)
          const ArkVtxoRowData(
            id: 'atlas-vtxo-01',
            amount: _balance,
            status: 'Expires in ~2 days',
            semantics: '150,000 sats, Expires in ~2 days',
            tone: ArkVtxoTone.normal,
          ),
      ],
    ),
    copy: const ArkVtxosCopy(
      vtxosTotalInArk: 'Total in Ark',
      vtxosEmptyBody: 'Bitcoin you receive shows up here.',
      vtxosBoardToArk: 'Board to Ark',
      vtxos: 'VTXOs',
    ),
    details: _vtxoDetails
        ? ArkVtxoDetailsPage(
            data: const ArkVtxoDetailsData(
              amount: _balance,
              headline: 'Expires in ~2 days',
              warning: null,
              note: 'Renewal extends the time before this VTXO expires.',
              noteWarning: false,
              canRenew: true,
              tone: ArkVtxoDetailTone.active,
              rows: [
                ArkVtxoDetailRowData(label: 'State', displayValue: 'Active'),
                ArkVtxoDetailRowData(
                  label: 'Expires',
                  displayValue: 'Block 720',
                ),
                ArkVtxoDetailRowData(
                  label: 'VTXO ID',
                  displayValue: 'atlas-vtxo-01',
                  copyValue: 'atlas-vtxo-01',
                  copiedMessage: 'Copied VTXO ID',
                ),
              ],
            ),
            copy: const ArkVtxoDetailsCopy(
              vtxoDetails: 'VTXO details',
              vtxosRenew: 'Renew',
            ),
            onBack: () => setState(() => _vtxoDetails = false),
            onRenew: _demo,
          )
        : null,
    onBack: _back,
    onBoard: () => _open('ark-board'),
    onFilter: (index) => setState(() => _filter = index),
    onOpen: (_) => setState(() => _vtxoDetails = true),
  );
}
