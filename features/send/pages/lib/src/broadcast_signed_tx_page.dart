import '../generated/l10n/send_localizations.dart' show SendLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

enum BroadcastSignedTxIssue {
  invalidTransaction,
  psbtFinalization,
  invalidPushTx,
  failed,
  alreadyInChain,
  rejected,
  outcomeUnknown,
  networkNotEnabled,
  unexpected;

  String localized(SendLocalizations copy) => switch (this) {
    invalidTransaction => copy.broadcastSignedTxErrorInvalidTransaction,
    psbtFinalization => copy.broadcastSignedTxErrorPsbtFinalization,
    invalidPushTx => copy.broadcastSignedTxErrorInvalidPushTx,
    failed => copy.broadcastSignedTxBroadcastError,
    alreadyInChain => copy.broadcastSignedTxErrorAlreadyInChain,
    rejected => copy.broadcastSignedTxErrorRejected,
    outcomeUnknown => copy.broadcastSignedTxErrorOutcomeUnknown,
    networkNotEnabled => copy.broadcastSignedTxErrorNetworkNotEnabled,
    unexpected => copy.oopsSomethingWentWrong,
  };
}

/// Paste a signed transaction, review it, or show the broadcast confirmation.
class BroadcastSignedTxPage extends StatefulWidget {
  const BroadcastSignedTxPage({
    super.key,
    required this.forSend,
    required this.onBack,
    required this.onPaste,
    required this.onCamera,
    required this.onNfc,
    required this.onScanPushTx,
    required this.onDone,
    this.review,
    this.sent = false,
    this.error,
    this.showPushTx = false,
    this.onSharePushTx,
    this.onBroadcast,
    this.broadcasting = false,
  });

  final bool forSend;
  final VoidCallback onBack;
  final ValueChanged<String> onPaste;
  final VoidCallback? onCamera;
  final VoidCallback? onNfc;
  final VoidCallback? onScanPushTx;
  final VoidCallback onDone;
  final Widget? review;

  /// The transaction is broadcast: only its confirmation shows.
  final bool sent;
  final BroadcastSignedTxIssue? error;
  final bool showPushTx;
  final VoidCallback? onSharePushTx;
  final VoidCallback? onBroadcast;
  final bool broadcasting;

  @override
  State<BroadcastSignedTxPage> createState() => _BroadcastSignedTxPageState();
}

class _BroadcastSignedTxPageState extends State<BroadcastSignedTxPage> {
  String _draft = '';

  @override
  Widget build(BuildContext context) {
    final copy = SendLocalizations.of(context);
    if (widget.sent) {
      return ColoredBox(
        color: PaymentAnimationPalette.standard.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: BullPaymentTransition(
                network: BullPaymentNetwork.bitcoin,
                phase: BullPaymentPhase.sending,
                progress: BullPaymentProgress(
                  steps: [copy.broadcastSignedTxSent],
                  completed: 1,
                  sentStep: 0,
                ),
                title: copy.broadcastSignedTxBroadcast,
                status: copy.broadcastSignedTxSent,
                useStatusCaption: true,
                extraFooterHeight: BullSizes.button + BullSpacing.page,
                onBack: widget.onBack,
                onDone: () {},
              ),
            ),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                0,
                BullSpacing.page,
                BullSpacing.page,
              ),
              child: BullButton.primary(
                label: copy.broadcastSignedTxDoneButton,
                onPressed: widget.onDone,
                uppercase: true,
              ),
            ),
          ],
        ),
      );
    }
    final review = widget.review;
    final reviewing = review != null;
    final entering = !reviewing;
    final colors = context.bull;

    return BullPageShell(
      title: copy.broadcastSignedTxBroadcast,
      onBack: widget.onBack,
      // The review section brings its own page gutter.
      applyHorizontalPadding: entering,
      // Pin actions so an error does not move them.
      footer: entering ? _inputActions(copy) : _broadcastActions(copy),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entering) ...[
            Semantics(
              header: true,
              child: Text(
                copy.broadcastSignedTxPageTitle,
                style: context.bullType.pageTitle.copyWith(color: colors.text),
              ),
            ),
            const Gap(BullSpacing.xs),
            BullText(
              copy.broadcastSignedTxLede,
              style: context.bullType.body,
              color: colors.textMuted,
            ),
            const Gap(BullSpacing.lg),
            BullInputText(
              value: _draft,
              label: copy.broadcastSignedTxPasteHint,
              minLines: 1,
              maxLines: 4,
              style: context.bullType.identifier,
              autocorrect: false,
              enableSuggestions: false,
              smartQuotesType: SmartQuotesType.disabled,
              smartDashesType: SmartDashesType.disabled,
              onChanged: (value) {
                _draft = value;
                widget.onPaste(value);
              },
            ),
          ],
          ?review,
          if (widget.error case final issue?) ...[
            const Gap(BullSpacing.md),
            if (reviewing)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.page,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: context.bull.error,
                      size: 20,
                    ),
                    const Gap(BullSpacing.xs),
                    Expanded(child: _errorText(context, issue.localized(copy))),
                  ],
                ),
              )
            else
              _errorText(context, issue.localized(copy)),
          ],
        ],
      ),
    );
  }

  Widget _errorText(BuildContext context, String message) => BullText(
    message,
    style: context.bullType.body,
    color: context.bull.error,
  );

  /// Prototype `st-broadcast` footer: three borderless sources in one row
  /// above the Broadcast action, which stays off until a transaction is read.
  Widget _inputActions(SendLocalizations copy) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // Each source is as wide as its own label, so a short one (NFC) leaves
      // room for a long one instead of truncating it in an equal third. Long
      // translations or large text wrap onto a second row.
      Wrap(
        alignment: WrapAlignment.spaceAround,
        children: [
          BullButton.ghost(
            label: copy.broadcastSignedTxCameraButton,
            onPressed: widget.onCamera,
            iconData: Icons.qr_code_scanner,
            iconFirst: true,
            compact: true,
            uppercase: true,
          ),
          BullButton.ghost(
            label: copy.broadcastSignedTxNfcButton,
            onPressed: widget.onNfc,
            compact: true,
            uppercase: true,
          ),
          BullButton.ghost(
            label: copy.broadcastSignedTxPushTxButton,
            onPressed: widget.onScanPushTx,
            compact: true,
            uppercase: true,
          ),
        ],
      ),
      const Gap(BullSpacing.xs),
      BullButton.primary(
        label: widget.forSend
            ? copy.continueButton
            : copy.broadcastSignedTxBroadcast,
        onPressed: null,
        uppercase: true,
      ),
    ],
  );

  Widget _broadcastActions(SendLocalizations copy) => widget.broadcasting
      ? Semantics(
          label: copy.sendSending,
          liveRegion: true,
          child: const BullShimmerLine(height: BullSizes.button),
        )
      : BullActionStack(
          primary: BullStackAction(
            label: widget.forSend
                ? copy.continueButton
                : copy.broadcastSignedTxBroadcast,
            onPressed: widget.onBroadcast,
          ),
          secondary: [
            if (widget.showPushTx)
              BullStackAction(
                label: copy.broadcastSignedTxPushTxButton,
                onPressed: widget.onSharePushTx,
              ),
          ],
        );
}

typedef BroadcastReviewIdentifier = ({
  int position,
  String value,
  int? amountSat,
  bool isTransactionId,
  VoidCallback? onShare,
  VoidCallback? onExplore,
});

typedef BroadcastReviewDetails = ({
  BroadcastReviewIdentifier transactionId,
  List<BroadcastReviewIdentifier> inputs,
  List<BroadcastReviewIdentifier> recipients,
  BroadcastReviewIdentifier? change,
  double? satPerVbyte,
  int? feeSat,
  int? totalDebitedSat,
  int totalOutputsSat,
  int? paidSat,
});

sealed class BroadcastReviewIssue {
  const BroadcastReviewIssue();

  const factory BroadcastReviewIssue.fetch(String txid) = _ReviewFetch;
  const factory BroadcastReviewIssue.noServers() = _ReviewNoServers;
  const factory BroadcastReviewIssue.input(String txid, int vout) =
      _ReviewInput;
  const factory BroadcastReviewIssue.unexpected() = _ReviewUnexpected;

  String _localized(SendLocalizations copy) => switch (this) {
    _ReviewFetch(:final txid) => copy.coreScreensFetchFailed(txid),
    _ReviewNoServers() => copy.coreScreensNoServersAvailable,
    _ReviewInput(:final txid, :final vout) =>
      copy.coreScreensInputResolutionFailed(vout, txid),
    _ReviewUnexpected() => copy.oopsSomethingWentWrong,
  };
}

final class _ReviewFetch extends BroadcastReviewIssue {
  final String txid;
  const _ReviewFetch(this.txid);
}

final class _ReviewNoServers extends BroadcastReviewIssue {
  const _ReviewNoServers();
}

final class _ReviewInput extends BroadcastReviewIssue {
  final String txid;
  final int vout;
  const _ReviewInput(this.txid, this.vout);
}

final class _ReviewUnexpected extends BroadcastReviewIssue {
  const _ReviewUnexpected();
}

/// Shared presentation for the signed-transaction review section.
class BroadcastTransactionReview extends StatelessWidget {
  final bool initial;
  final bool loading;
  final BroadcastReviewIssue? issue;
  final Widget? topWidget;
  final BroadcastReviewDetails? details;
  final Widget? feePriorityWidget;
  final bool outputsExceedInputs;
  final bool changeOutputUnknown;

  const BroadcastTransactionReview({
    super.key,
    this.initial = false,
    this.loading = false,
    this.issue,
    this.topWidget,
    this.details,
    this.feePriorityWidget,
    this.outputsExceedInputs = false,
    this.changeOutputUnknown = false,
  });

  @override
  Widget build(BuildContext context) {
    final copy = SendLocalizations.of(context);
    final failure = issue;
    final scope = BullAmountScope.maybeOf(context);
    final snapshot = scope?.snapshot;
    final unit = snapshot?.unit ?? BitcoinUnit.sats;
    final visible = snapshot?.isReady == true && snapshot?.hideAmounts == false;
    String magnitude(int sats, BitcoinUnit unit) =>
        FormatAmount.reviewMagnitude(
          sats,
          unit,
          locale: bullDateLocale(context),
          showAmount: visible,
          hiddenAmount: copy.amountHidden,
        );
    String signed(int value, bool debit) => bullSignedAmount(
      magnitude(value, BitcoinUnit.sats),
      visible && debit ? BullAmountSign.debit : BullAmountSign.none,
    );
    String sats(int value) => '${signed(value, true)} ${BitcoinUnit.sats.code}';
    Widget amountValue(int value, {bool debit = false}) {
      final digits = signed(value, debit);
      return visible
          ? BullAmountText(
              amount: digits,
              unit: BitcoinUnit.sats.code,
              textAlign: TextAlign.end,
            )
          : Text('$digits ${BitcoinUnit.sats.code}', textAlign: TextAlign.end);
    }

    return Padding(
      padding: const EdgeInsets.all(BullSpacing.page),
      child: initial
          ? const SizedBox.shrink()
          : loading
          ? Semantics(
              label: copy.coreScreensResolvingInputs,
              liveRegion: true,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: BullSpacing.md,
                children: [
                  BullShimmerLine(width: 190, height: 44),
                  BullShimmerLine(),
                  BullShimmerLine(),
                  BullShimmerLine(),
                ],
              ),
            )
          : failure != null
          ? BullNotice(
              body: failure._localized(copy),
              tone: BullNoticeTone.error,
              tinted: true,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (topWidget case final widget?) ...[
                  widget,
                  const Gap(BullSpacing.md),
                ],
                if (details case final data?) ...[
                  BullAmountHero(
                    amount: magnitude(
                      data.paidSat ?? data.totalOutputsSat,
                      unit,
                    ),
                    unit: unit.code.toUpperCase(),
                    unitTooltip: unit == BitcoinUnit.btc
                        ? copy.amountSwitchToSats
                        : copy.amountSwitchToBtc,
                    onUnitTap: scope == null || snapshot?.isReady != true
                        ? null
                        : () => scope.changeDefaultUnit(unit),
                    sign: visible && data.paidSat != null
                        ? BullAmountSign.debit
                        : BullAmountSign.none,
                    status: data.paidSat == null
                        ? copy.sendReviewTotalOutputs
                        : null,
                  ),
                  const Gap(BullSpacing.lg),
                  _details(context, copy, data, sats, amountValue),
                ],
                ?feePriorityWidget,
                if (outputsExceedInputs) ...[
                  const Gap(BullSpacing.md),
                  BullNotice(
                    body: copy.coreScreensOutputsExceedInputs,
                    tone: BullNoticeTone.error,
                    tinted: true,
                  ),
                ],
                if (changeOutputUnknown) ...[
                  const Gap(BullSpacing.md),
                  BullNotice(body: copy.coreScreensChangeOutputUnknown),
                ],
              ],
            ),
    );
  }

  Widget _details(
    BuildContext context,
    SendLocalizations copy,
    BroadcastReviewDetails data,
    String Function(int) signedSats,
    Widget Function(int, {bool debit}) amountValue,
  ) => BullDetailsTable(
    framed: false,
    items: [
      _identifier(
        context,
        copy,
        copy.transactionDetailLabelTransactionId,
        data.transactionId,
        amountValue,
      ),
      if (data.inputs.isEmpty)
        _fact(copy.coreScreensFromLabel, copy.coreScreensUnknown),
      for (final row in data.inputs)
        _identifier(
          context,
          copy,
          copy.sendReviewInput(row.position),
          row,
          amountValue,
        ),
      for (final row in data.recipients)
        _identifier(
          context,
          copy,
          data.paidSat == null
              ? copy.sendReviewOutput(row.position)
              : copy.sendToRecipientNumber(row.position),
          row,
          amountValue,
        ),
      if (data.change case final row?)
        _identifier(context, copy, copy.sendReviewChange, row, amountValue),
      if (data.satPerVbyte case final rate?)
        BullDetailsTableItem(
          label: copy.coreScreensFeeRateLabel,
          mutedLabel: true,
          displayWidget: BullAmountText(
            amount: rate.toStringAsFixed(1),
            unit: copy.sendSatsPerVB,
            semanticsLabel: copy.coreScreensFeeRateValue(
              rate.toStringAsFixed(1),
            ),
            textAlign: TextAlign.end,
          ),
        ),
      _fees(context, copy, data.feeSat, signedSats, amountValue),
      if (data.totalDebitedSat case final total?)
        BullDetailsTableItem(
          label: copy.sendReviewTotalToSend,
          mutedLabel: true,
          displayWidget: amountValue(total, debit: true),
        ),
    ],
  );

  Widget _fact(String label, String value) => BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    displayWidget: Text(value, textAlign: TextAlign.end),
  );

  Widget _identifier(
    BuildContext context,
    SendLocalizations copy,
    String label,
    BroadcastReviewIdentifier row,
    Widget Function(int) amountValue,
  ) {
    final share = row.onShare;
    final explore = row.onExplore;
    final value = row.value.isEmpty
        ? Text(copy.coreScreensUnknown, textAlign: TextAlign.end)
        : share == null && explore == null
        ? BullCopyValue(
            value: row.value,
            copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
            textAlign: TextAlign.end,
            semanticsLabel: label,
            copiedMessage: copy.copiedToClipboard,
          )
        : BullValueLink(
            value: row.value,
            textAlign: TextAlign.end,
            semanticsLabel: label,
            copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
            copiedMessage: copy.copiedToClipboard,
            actions: [
              if (explore != null)
                BullValueAction(
                  label: copy.viewerViewInExplorer,
                  onPressed: explore,
                ),
              if (share != null)
                BullValueAction(label: copy.txDetailsShare, onPressed: share),
            ],
          );
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: switch (row.amountSat) {
        final detail? => Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [value, amountValue(detail)],
        ),
        null => value,
      },
    );
  }

  Widget _fees(
    BuildContext context,
    SendLocalizations copy,
    int? sats,
    String Function(int) signedSats,
    Widget Function(int, {bool debit}) amountValue,
  ) {
    final label = copy.sendReviewFees;
    if (sats == null) {
      return _fact(label, copy.mempoolServerStatusUnknown);
    }
    final amount = signedSats(sats);
    final value = amountValue(sats, debit: true);
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: BullTextLink(
        text: amount,
        textWidget: value,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $amount',
        onTap: () => BullBottomSheet.show<void>(
          context: context,
          child: BullFeeSheet(
            title: copy.txDetailsFeeDetails,
            rows: [
              BullFeeLine(
                label: copy.coreScreensNetworkFeesLabel,
                value: amount,
                valueWidget: value,
              ),
            ],
            total: BullFeeLine(
              label: copy.txDetailsTotalFees,
              value: amount,
              valueWidget: value,
            ),
            explanation: copy.txDetailsFeeExplanation,
          ),
        ),
      ),
    );
  }
}
