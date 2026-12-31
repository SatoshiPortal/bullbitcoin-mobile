import 'package:ark_pages/ark_pages.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/ark_demo.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/viewer/atlas_amount_preview.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:send_pages/send_pages.dart'
    show
        SendAddressInput,
        SendDestinationError,
        SendDestinationKind,
        SendPaymentPage;

enum _PayStep { address, amount, review }

/// What each variant of the payment route shows and where it leads: the step,
/// the destination and amount, what the review debits, whether Ark refused the
/// request, the variant a continue moves to and the one a back returns to.
typedef _Pay = ({
  _PayStep step,
  String destination,
  int sats,
  int debit,
  bool refused,
  String? next,
  String? back,
});

const _pays = <String, _Pay>{
  'address': (
    step: _PayStep.address,
    destination: '',
    sats: 0,
    debit: 0,
    refused: false,
    next: null,
    back: null,
  ),
  'address-filled': (
    step: _PayStep.address,
    destination: demoArkAddress,
    sats: 0,
    debit: 0,
    refused: false,
    next: 'amount',
    back: null,
  ),
  'address-invoice': (
    step: _PayStep.address,
    destination: demoArkInvoice25000,
    sats: 0,
    debit: 0,
    refused: false,
    next: 'review-invoice',
    back: null,
  ),
  'address-invalid': (
    step: _PayStep.address,
    destination: 'not-an-address',
    sats: 0,
    debit: 0,
    refused: true,
    next: null,
    back: null,
  ),
  'amount': (
    step: _PayStep.amount,
    destination: demoArkAddress,
    sats: 0,
    debit: 0,
    refused: false,
    next: null,
    back: 'address-filled',
  ),
  'amount-ready': (
    step: _PayStep.amount,
    destination: demoArkAddress,
    sats: demoArkPaymentAmount,
    debit: 0,
    refused: false,
    next: 'review',
    back: 'address-filled',
  ),
  'amount-large': (
    step: _PayStep.amount,
    destination: demoArkAddress,
    sats: demoArkPaymentLargeAmount,
    debit: 0,
    refused: false,
    next: 'review-large',
    back: 'address-filled',
  ),
  'amount-minimum': (
    step: _PayStep.amount,
    destination: demoArkAddress,
    sats: demoArkMinimumNet,
    debit: 0,
    refused: false,
    next: 'review-minimum',
    back: 'address-filled',
  ),
  'amount-rejected': (
    step: _PayStep.amount,
    destination: demoArkAddress,
    sats: demoArkPaymentRejectedAmount,
    debit: 0,
    refused: true,
    next: 'amount-rejected',
    back: 'address-filled',
  ),
  'amount-over-balance': (
    step: _PayStep.amount,
    destination: demoArkAddress,
    sats: demoArkPaymentOverBalance,
    debit: 0,
    refused: true,
    next: 'amount-over-balance',
    back: 'address-filled',
  ),
  'amount-unavailable': (
    step: _PayStep.amount,
    destination: demoArkAddress,
    sats: demoArkPaymentAmount,
    debit: 0,
    refused: true,
    next: 'amount-unavailable',
    back: 'address-filled',
  ),
  'review': (
    step: _PayStep.review,
    destination: demoArkAddress,
    sats: demoArkPaymentAmount,
    debit: demoArkPaymentDebit,
    refused: false,
    next: null,
    back: 'amount-ready',
  ),
  'review-large': (
    step: _PayStep.review,
    destination: demoArkAddress,
    sats: demoArkPaymentLargeAmount,
    debit: demoArkPaymentLargeDebit,
    refused: false,
    next: null,
    back: 'amount-large',
  ),
  'review-minimum': (
    step: _PayStep.review,
    destination: demoArkAddress,
    sats: demoArkMinimumNet,
    debit: demoArkPaymentMinimumDebit,
    refused: false,
    next: null,
    back: 'amount-minimum',
  ),
  'review-invoice': (
    step: _PayStep.review,
    destination: demoArkInvoice25000,
    sats: demoArkPaymentAmount,
    debit: demoArkPaymentDebit,
    refused: false,
    next: null,
    back: 'address-invoice',
  ),
};

/// The variant a destination typed, pasted or scanned selects.
const _typedAddresses = {
  '': 'address',
  demoArkAddress: 'address-filled',
  demoArkInvoice25000: 'address-invoice',
};

/// The variant an amount typed selects.
const _typedPayAmounts = {
  '': 'amount',
  '$demoArkPaymentAmount': 'amount-ready',
  '$demoArkPaymentLargeAmount': 'amount-large',
  '$demoArkPaymentOverBalance': 'amount-over-balance',
  '$demoArkMinimumNet': 'amount-minimum',
  '$demoArkPaymentRejectedAmount': 'amount-rejected',
};

/// What each amount variant of the board route shows and where it leads.
typedef _BoardAmount = ({
  int sats,
  ArkBoardAmountIssue? issue,
  bool minimumMissed,
  String? review,
});

const _boardAmounts = <String, _BoardAmount>{
  'empty': (sats: 0, issue: null, minimumMissed: false, review: null),
  'amount': (
    sats: demoArkBoardAmount,
    issue: null,
    minimumMissed: false,
    review: 'review',
  ),
  'large': (
    sats: demoArkBoardLargeAmount,
    issue: null,
    minimumMissed: false,
    review: 'review-large',
  ),
  'minimum': (
    sats: demoArkBoardBelowMinimum,
    issue: null,
    minimumMissed: true,
    review: null,
  ),
  'available': (
    sats: demoArkBoardAvailable,
    issue: null,
    minimumMissed: false,
    review: 'refused',
  ),
  'refused': (
    sats: 0,
    issue: ArkBoardAmountIssue.insufficient,
    minimumMissed: false,
    review: null,
  ),
  'insufficient': (
    sats: demoArkBoardAboveAvailable,
    issue: ArkBoardAmountIssue.insufficient,
    minimumMissed: false,
    review: null,
  ),
};

/// The review each amount leads to: what the wallet keeps, what it is debited,
/// and the amount variant a back gesture returns to.
const _boardReviews = <String, ({int net, int debit, String back})>{
  'review': (net: demoArkBoardNet, debit: demoArkBoardDebit, back: 'amount'),
  'review-large': (
    net: demoArkBoardLargeNet,
    debit: demoArkBoardLargeDebit,
    back: 'large',
  ),
};

/// The variant an amount typed in the field selects.
/// Only complete fixture amounts select another variant. Intermediate input
/// stays in the real amount field.
const _boardTyped = {
  '': 'empty',
  '$demoArkBoardAmount': 'amount',
  '$demoArkBoardLargeAmount': 'large',
  '$demoArkBoardBelowMinimum': 'minimum',
  '$demoArkBoardAvailable': 'available',
  '$demoArkBoardAboveAvailable': 'insufficient',
};

/// The Ark routes render from deterministic observations, never a native Ark
/// client or a real payment. Every state is a fixed variant of its route.
class ArkFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ArkFrame({super.key, required this.entry});

  static const _renewalThresholdBlocks = 1008;
  static const _vtxoBlocksLeft = 288;
  static const _vtxoExpiryHeight = 720;
  static const _vtxo =
      '9f52dc08b371f4336f78a772bcf470ace23ae13404617ddcc0ade751a4074ef1:0';

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _route);

  Widget _route(BuildContext context) => switch (entry.id) {
    'ark-root' => _settings(context),
    'ark-account' => _account(context),
    'ark-board' => _board(context),
    'ark-exit-request' => _exitRequest(context),
    'ark-exits' => _exits(context),
    'ark-info' => _info(context),
    'ark-pay' => _pay(context),
    'ark-review' => _review(context),
    'ark-vtxos' => _vtxos(context),
    'ark-claim-recovery' || 'ark-unavailable' => ArkUnavailablePage(
      onBack: () => AtlasLink.back(context),
    ),
    _ => throw StateError('No Ark fixture for ${entry.id}'),
  };

  Widget _settings(BuildContext context) => ArkSettingsPage(
    data: const ArkSettingsData(enabled: true, busy: false, failure: null),
    nextRound: const ArkNextRoundCard(status: ArkNextRoundInSeconds(45)),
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

  Widget _account(BuildContext context) {
    final details =
        AtlasFixtureVariants.of(context, 'ark-account') == 'movement-details';
    void close() =>
        AtlasFixtureVariants.select(context, 'ark-account', 'overview');
    return PopScope(
      canPop: !details,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && details) close();
      },
      child: details
          ? ArkMovementDetailsPage(
              data: ArkMovementDetailsData(
                title: ArkMovementDetailsTitle.board,
                incoming: true,
                sats: BigInt.from(150000),
                hidden: AtlasWalletScope.of(context).hideAmounts,
                unfundedBoard: false,
                outcomeUnknown: false,
                rows: const [
                  ArkMovementWalletRow(incoming: true),
                  ArkMovementStatusRow(ArkMovementDisplayStatus.successful),
                ],
              ),
              onClose: close,
            )
          : ArkAccountPage(
              data: ArkAccountData(
                enabled: true,
                hasSnapshot: true,
                loading: false,
                sats: BigInt.from(150000),
                hidden: AtlasWalletScope.of(context).hideAmounts,
                qualifier: null,
                attention: null,
              ),
              activity: ArkActivityPage(
                data: ArkActivityData(
                  hidden: AtlasWalletScope.of(context).hideAmounts,
                  rows: [
                    ArkActivityRowData(
                      index: 0,
                      sats: BigInt.from(150000),
                      direction: ArkMovementFlow.incoming,
                      kind: ArkMovementDisplayKind.board,
                      status: ArkMovementDisplayStatus.successful,
                      createdAt: demoArkToday(19, 8),
                    ),
                  ],
                ),
                onOpen: (_) => AtlasFixtureVariants.select(
                  context,
                  'ark-account',
                  'movement-details',
                ),
              ),
              fiat: const ArkFiat(value: 150, currencyCode: 'USD'),
              onBack: () => AtlasLink.back(context),
              onSend: () => AtlasLink.open(context, 'ark-pay'),
              onReceive: () => AtlasLink.open(context, 'ark-receive'),
              onVtxos: () => AtlasLink.open(context, 'ark-vtxos'),
              onSettings: () => AtlasLink.open(context, 'ark-root'),
              onRefresh: simulateAtlasRefresh,
              onRetry: () {},
            ),
    );
  }

  Widget _board(BuildContext context) {
    final variant = AtlasFixtureVariants.of(context, 'ark-board');
    final review = _boardReviews[variant];
    if (review != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            AtlasFixtureVariants.select(context, 'ark-board', review.back);
          }
        },
        child: ArkBoardPage(
          data: ArkBoardData(
            busy: false,
            hidden: AtlasWalletScope.of(context).hideAmounts,
            review: ArkBoardReviewData(
              netSats: BigInt.from(review.net),
              fiat: demoArkFiatValue(review.net),
              retryConfirm: false,
              failure: null,
              defaultSourceWallet: true,
              totalFeeSats: BigInt.from(demoArkBoardFee),
              minerFeeSats: BigInt.from(demoArkBoardMinerFee),
              arkFeeSats: BigInt.from(demoArkBoardArkFee),
              totalDebitSats: BigInt.from(review.debit),
            ),
          ),
          onBack: () =>
              AtlasFixtureVariants.select(context, 'ark-board', review.back),
          onConfirm: () {},
        ),
      );
    }
    final amount =
        _boardAmounts[variant] ??
        (throw StateError('no ark-board amount variant $variant'));
    final shown = amount.sats == 0 ? '' : amount.sats.toString();
    return ArkBoardAmountPage(
      key: ValueKey(variant),
      data: ArkBoardAmountData(
        availableSats: BigInt.from(demoArkBoardAvailable),
        hidden: AtlasWalletScope.of(context).hideAmounts,
        input: shown,
        issue: amount.issue,
        amountError: null,
        minimumSats: demoArkBoardMinimum,
        minimumMissed: amount.minimumMissed,
        failure: null,
        busy: false,
        inputDisabled: false,
        unavailable: false,
      ),
      fiat: amount.sats == 0 ? null : demoArkFiatValue(amount.sats),
      onBack: () => AtlasLink.back(context),
      onContinue: switch (amount.review) {
        final next? => () => AtlasFixtureVariants.select(
          context,
          'ark-board',
          next,
        ),
        null => null,
      },
      // The field reports its initial text too; only an edit moves on.
      onEdit: (value) {
        if (_boardTyped[value] case final next? when value != shown) {
          AtlasFixtureVariants.select(context, 'ark-board', next);
        }
      },
    );
  }

  Widget _exitRequest(BuildContext context) {
    final variant = AtlasFixtureVariants.of(context, 'ark-exit-request');
    final selectedOnly = variant != 'all';
    final selected = variant == 'selected';
    final hasSelection = !selectedOnly || selected;
    return ArkExitRequestPage(
      data: ArkExitRequestData(
        claim: false,
        ready: hasSelection,
        selectedOnly: selectedOnly,
        consumed: false,
        ids: hasSelection ? const [_vtxo] : const [],
        valueSats: hasSelection ? demoArkVtxoSats : BigInt.zero,
        hidden: AtlasWalletScope.of(context).hideAmounts,
        destination: '',
        maximum: '',
        eligible: [
          ArkExitChoiceData(
            id: _vtxo,
            sats: demoArkVtxoSats,
            blocksLeft: _vtxoBlocksLeft,
            selected: selected,
          ),
        ],
        fees: ArkExitEstimateData(
          loading: false,
          failure: null,
          totalSats: hasSelection ? demoArkExitFee : null,
          breakdown: hasSelection
              ? (
                  broadcast: demoArkExitBroadcastFee,
                  claim: demoArkExitClaimFee,
                  net: demoArkExitNet,
                )
              : null,
        ),
      ),
      onBack: () => AtlasLink.back(context),
      // Starting an emergency exit opens a native-quote-backed sheet in the
      // app, not the standalone operation review route.
      onContinue: () {},
      onSelectMode: (value) => AtlasFixtureVariants.select(
        context,
        'ark-exit-request',
        value ? 'selected-empty' : 'all',
      ),
      onSelectAll: (value) => AtlasFixtureVariants.select(
        context,
        'ark-exit-request',
        value ? 'selected' : 'selected-empty',
      ),
      onSelectVtxo: (_, value) => AtlasFixtureVariants.select(
        context,
        'ark-exit-request',
        value ? 'selected' : 'selected-empty',
      ),
      onDestination: (_) {},
      onMaximum: (_) {},
    );
  }

  Widget _exits(BuildContext context) {
    final variant = AtlasFixtureVariants.of(context, 'ark-exits');
    if (variant == 'details') {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            AtlasFixtureVariants.select(context, 'ark-exits', 'list');
          }
        },
        child: ArkExitDetailsPage(
          sats: demoArkExitSats,
          hidden: AtlasWalletScope.of(context).hideAmounts,
          status: ArkExitDisplayStatus.pending,
          hasClaimableHeight: false,
          showSteps: true,
          stale: false,
          onBack: () =>
              AtlasFixtureVariants.select(context, 'ark-exits', 'list'),
          onRefresh: simulateAtlasRefresh,
        ),
      );
    }
    return ArkExitsPage(
      data: ArkExitsData(
        online: true,
        empty: false,
        available: true,
        hidden: AtlasWalletScope.of(context).hideAmounts,
        stale: false,
        recovery: false,
        waitingSats: null,
        rows: [
          ArkExitRowData(
            id: '85cf7412dbe356273a1f0698c42cc99d3327d7ff7e90c64663bfa1673f0752ad:0',
            sats: demoArkExitSats,
            status: ArkExitDisplayStatus.pending,
            vtxoCount: 1,
            tone: ArkExitTone.warning,
          ),
        ],
      ),
      detail: null,
      onBack: () => AtlasLink.back(context),
      onNewExit: () => AtlasLink.open(context, 'ark-exit-request'),
      onSendOnChain: () => AtlasLink.open(context, 'ark-pay'),
      onRefresh: simulateAtlasRefresh,
      onDetails: (_) =>
          AtlasFixtureVariants.select(context, 'ark-exits', 'details'),
    );
  }

  Widget _info(BuildContext context) => ArkInformationPage(
    data: ArkInformationData(
      arkUrl: Uri.https('ark.regtest.example.invalid'),
      primaryEsploraUrl: Uri.https('esplora.regtest.example.invalid'),
      hasServerInfo: true,
      serverPublicKey:
          '0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798',
      minimumBoardSats: BigInt.from(1000),
      boardConfirmations: 1,
      vtxoLifetimeBlocks: 4320,
      roundIntervalSeconds: 60,
      renewalThresholdBlocks: _renewalThresholdBlocks,
    ),
    onBack: () => AtlasLink.back(context),
  );

  Widget _pay(BuildContext context) {
    final variant = AtlasFixtureVariants.of(context, 'ark-pay');
    void select(String value) =>
        AtlasFixtureVariants.select(context, 'ark-pay', value);
    final pay =
        _pays[variant] ?? (throw StateError('no ark-pay variant $variant'));
    final shown = pay.sats == 0 ? '' : pay.sats.toString();
    final wallet = AtlasWalletScope.of(context);
    final loc = arkLocalizationsOf(context);
    void back() => switch (pay.back) {
      final back? => select(back),
      null => AtlasLink.back(context),
    };
    final next = pay.next;
    final onContinue = next == null ? null : () => select(next);
    return PopScope(
      canPop: pay.back == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) select(pay.back ?? 'address');
      },
      child: pay.step == _PayStep.review
          ? ArkPaymentReviewPage(
              review: _paymentReview(context, pay),
              onBack: back,
              onRetry: () => select(pay.back ?? 'address'),
              onConfirm: onContinue,
            )
          : AtlasAmountPreview(
              key: ValueKey(variant),
              initialSat: pay.sats == 0 ? null : pay.sats,
              editable: true,
              builder: (controller) => SendPaymentPage(
                recipient: SendAddressInput(
                  value: pay.destination,
                  enabled: true,
                  recognised: !pay.refused && pay.destination.isNotEmpty,
                  kind: pay.destination == demoArkInvoice25000
                      ? SendDestinationKind.lightningInvoice
                      : SendDestinationKind.ark,
                  amountSat: pay.destination == demoArkInvoice25000
                      ? 25000
                      : null,
                  error: pay.refused ? SendDestinationError.invalid : null,
                  onScan: () {},
                  onInput: (value) {
                    if (value != pay.destination) {
                      select(_typedAddresses[value] ?? 'address-invalid');
                    }
                  },
                ),
                amount: (
                  canonicalUnit: .sats,
                  controller:
                      controller ??
                      (throw StateError('Missing payment amount editor')),
                  currencyCode: null,
                  currencies: const [],
                  isLiquid: false,
                  fixedByRequest: false,
                  issue: null,
                  focusNode: null,
                  onEntryChanged: (entry) {
                    final value = entry.sats?.toString() ?? '';
                    if (_typedPayAmounts[value] case final next?
                        when entry.isEdit && value != shown) {
                      select(next);
                    }
                  },
                  isMax: false,
                  maxLoading: false,
                  maxAmountSat: null,
                ),
                amountEquivalent: pay.sats == 0
                    ? ''
                    : demoArkFiatValue(pay.sats).text(context),
                externalIssue: switch (variant) {
                  'amount-over-balance' => (
                    message: loc.insufficient,
                    concernsAmount: true,
                  ),
                  'amount-unavailable' => (
                    message: loc.unavailable,
                    concernsAmount: false,
                  ),
                  'amount-rejected' => (
                    message: loc.arkInvalid,
                    concernsAmount: true,
                  ),
                  _ => null,
                },
                recipientReady: pay.step == _PayStep.amount,
                recipientAddress: pay.step == _PayStep.amount
                    ? pay.destination
                    : null,
                balanceSat: wallet.hideAmounts ? null : demoArkVtxoSats.toInt(),
                balanceText: wallet.hideAmounts ? loc.hiddenAmount : null,
                walletId: null,
                wallets: const [],
                fixedSource: (label: loc.arkTitle, network: loc.arkTitle),
                unit: wallet.unit,
                onUnitChanged: (unit) => wallet.unit = unit,
                onWalletChanged: null,
                onBack: back,
                onSettings: () {},
                onMax: null,
                maxDisabledHint: loc.arkMaxPaymentUnavailable,
                onContinue: onContinue,
                isBusy: false,
                showMax: true,
                showSettings: false,
              ),
            ),
    );
  }

  Widget _review(BuildContext context) => ArkOperationReviewPage(
    data: const ArkOperationReviewData(
      isPayment: true,
      loading: false,
      unavailable: false,
      canConfirm: true,
      failure: null,
      rows: [],
    ),
    // The internal transfer opens Ark's payment review, not a renewal quote.
    header: _paymentReview(context, (
      step: _PayStep.review,
      destination: demoArkBitcoinAddress,
      sats: demoArkPaymentAmount,
      debit: demoArkPaymentDebit,
      refused: false,
      next: null,
      back: null,
    )),
    onBack: () => AtlasLink.back(context),
    onRetry: null,
    onConfirm: () {},
  );

  List<Widget> _paymentReview(BuildContext context, _Pay pay) => [
    ArkPaymentReviewSummary(
      netSats: BigInt.from(pay.sats),
      fiat: demoArkFiatValue(pay.sats),
      destination: pay.destination,
      isInvoice: pay.destination == demoArkInvoice25000,
      feeSats: BigInt.from(demoArkPaymentFee),
      totalDebitSats: BigInt.from(pay.debit),
      hidden: AtlasWalletScope.of(context).hideAmounts,
      onShare: () {},
    ),
  ];

  Widget _vtxos(BuildContext context) {
    final variant = AtlasFixtureVariants.of(context, 'ark-vtxos');
    final activeFilter = switch (variant) {
      'active' => ArkVtxoFilterKind.active,
      'expiring' => ArkVtxoFilterKind.expiring,
      'expired' => ArkVtxoFilterKind.expired,
      'locked' => ArkVtxoFilterKind.locked,
      _ => ArkVtxoFilterKind.all,
    };
    // The unknown-state VTXO makes the total unknowable, as in the app.
    final known = variant == 'known';
    final showsExpiring =
        activeFilter == ArkVtxoFilterKind.all ||
        activeFilter == ArkVtxoFilterKind.expiring;
    final showsOther = activeFilter == ArkVtxoFilterKind.all && !known;
    final detailsExpiring = variant == 'details';
    final detailsUnknown = variant == 'details-unknown';
    final details = detailsExpiring || detailsUnknown;
    final filters = [
      for (final (kind, count) in [
        (ArkVtxoFilterKind.all, known ? 1 : 2),
        (ArkVtxoFilterKind.active, 0),
        (ArkVtxoFilterKind.expiring, 1),
        (ArkVtxoFilterKind.expired, 0),
        (ArkVtxoFilterKind.locked, 0),
      ])
        ArkVtxoFilterData(
          kind: kind,
          count: count,
          selected: activeFilter == kind,
        ),
    ];
    return PopScope(
      canPop: !details,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && details) {
          AtlasFixtureVariants.select(context, 'ark-vtxos', 'all');
        }
      },
      child: ArkVtxosPage(
        data: ArkVtxosData(
          hidden: AtlasWalletScope.of(context).hideAmounts,
          warning: null,
          isEmpty: false,
          activeFilter: activeFilter,
          filters: filters,
          summary: known
              ? ArkVtxoSummaryData(
                  totalSats: demoArkVtxoSats,
                  liveCount: 1,
                  nextExpiryBlocks: _vtxoBlocksLeft,
                )
              : const ArkVtxoSummaryData(
                  totalSats: null,
                  liveCount: null,
                  nextExpiryBlocks: null,
                ),
          rows: [
            if (showsExpiring)
              ArkVtxoRowData(
                id: _vtxo,
                sats: demoArkVtxoSats,
                tone: ArkVtxoTone.expiring,
                blocksLeft: _vtxoBlocksLeft,
                state: ArkVtxoStateKind.spendable,
              ),
            if (showsOther)
              ArkVtxoRowData(
                id: demoArkOtherVtxo,
                sats: demoArkOtherVtxoSats,
                tone: ArkVtxoTone.other,
                blocksLeft: null,
                state: ArkVtxoStateKind.unknown,
              ),
          ],
        ),
        details: details
            ? ArkVtxoDetailsPage(
                data: ArkVtxoDetailsData(
                  id: detailsUnknown ? demoArkOtherVtxo : _vtxo,
                  anchor: detailsUnknown ? demoArkOtherVtxo : _vtxo,
                  sats: detailsUnknown ? demoArkOtherVtxoSats : demoArkVtxoSats,
                  hidden: AtlasWalletScope.of(context).hideAmounts,
                  tone: detailsUnknown
                      ? ArkVtxoDetailTone.other
                      : ArkVtxoDetailTone.expiring,
                  state: detailsUnknown
                      ? ArkVtxoStateKind.unknown
                      : ArkVtxoStateKind.spendable,
                  renewing: false,
                  expiryHeight: _vtxoExpiryHeight,
                  blocksLeft: detailsUnknown ? null : _vtxoBlocksLeft,
                  renewalThresholdBlocks: _renewalThresholdBlocks,
                  createdAt: detailsUnknown ? null : demoArkVtxoCreatedAt,
                  warning: null,
                  canRenew: !detailsUnknown,
                  onShareId: () {},
                  onShareAnchor: () {},
                  onAnchorExplorer: () {},
                ),
                onBack: () =>
                    AtlasFixtureVariants.select(context, 'ark-vtxos', 'all'),
                onRenew: () {},
              )
            : null,
        onBack: () => AtlasLink.back(context),
        onBoard: () => AtlasLink.open(context, 'ark-board'),
        onOpenFilters: () => ArkVtxosFilterSheet.show(
          context,
          filters: filters,
          onSelected: (index) => AtlasFixtureVariants.select(
            context,
            'ark-vtxos',
            ArkVtxoFilterKind.values[index].name,
          ),
        ),
        // The details opened are those of the VTXO that was touched.
        onOpen: (id) => AtlasFixtureVariants.select(
          context,
          'ark-vtxos',
          const {demoArkOtherVtxo: 'details-unknown'}[id] ?? 'details',
        ),
      ),
    );
  }
}
