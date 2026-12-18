import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Icon, MaterialLocalizations, TimeOfDay;
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

import 'send_payment_issue.dart';

typedef PaymentReviewConversion = ({
  String enteredText,
  String currencyCode,
  DateTime quotedAt,
});

typedef PaymentReviewRecipient = ({
  String value,
  int? amountSat,
  PaymentReviewConversion? conversion,
  void Function(String title)? onOpen,
  VoidCallback? onShare,
  VoidCallback? onExplore,
});

enum PaymentReviewReferenceKind { swap, order, transfer }

enum PaymentReviewFeeKind {
  network,
  lockup,
  claim,
  server,
  service,
  original,
  sender,
}

enum PaymentReviewPriority { fastest, economic, slow, custom }

enum PaymentReviewActionKind { confirm, sending, broadcast }

typedef PaymentReviewFeePriority = ({
  PaymentReviewPriority priority,
  double? satPerVbyte,
});

typedef PaymentReviewWarnings = ({
  double? feePercent,
  double? providerFeePercent,
  bool slow,
  bool unconfidential,
});

typedef PaymentReviewError = ({SendPaymentIssue body, SendPaymentIssue? title});

final class PaymentReviewData {
  final int? recipientSat;
  final int? debitSat;
  final int? feeSat;
  final int? preparedOutputSat;
  final bool estimated;
  final List<({PaymentReviewFeeKind kind, int sats})> feeComponents;
  final PaymentReviewFeePriority? feePriority;
  final String? walletLabel;
  final List<PaymentReviewRecipient> recipients;
  final bool lightning;
  final bool multipleRecipients;
  final ({PaymentReviewReferenceKind kind, String value})? reference;
  final bool isSelfTransfer;
  final bool? payjoin;
  final String? note;
  final ({int count, int spendableSat})? selection;
  final PaymentReviewConversion? conversion;
  final ({String currency, double rate})? fiat;
  final bool awaitingAmounts;

  const PaymentReviewData({
    required this.recipientSat,
    required this.debitSat,
    required this.feeSat,
    required this.recipients,
    this.preparedOutputSat,
    this.estimated = false,
    this.feeComponents = const [],
    this.feePriority,
    this.walletLabel,
    this.lightning = false,
    this.multipleRecipients = false,
    this.reference,
    this.isSelfTransfer = false,
    this.payjoin,
    this.note,
    this.selection,
    this.conversion,
    this.fiat,
    this.awaitingAmounts = false,
  });
}

class PaymentReviewAction extends StatelessWidget {
  final PaymentReviewActionKind kind;
  final VoidCallback? onPressed;

  const PaymentReviewAction({
    super.key,
    required this.kind,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    return BullActionStack(
      primary: BullStackAction(
        label: switch (kind) {
          PaymentReviewActionKind.confirm => copy.sendConfirm,
          PaymentReviewActionKind.sending => copy.sendSending,
          PaymentReviewActionKind.broadcast => copy.sendBroadcastTransaction,
        },
        onPressed: onPressed,
      ),
    );
  }
}

/// Presents a prepared payment. The feature owns the payment and native
/// navigation; this page resolves copy, amounts, facts and review notices.
class PaymentReviewPage extends StatelessWidget {
  final bool isSweep;
  final PaymentReviewData data;
  final BitcoinUnit unit;
  final VoidCallback? onUnitTap;
  final VoidCallback? onNote;
  final ValueChanged<bool>? onPayjoin;
  final PaymentReviewError? error;
  final PaymentReviewWarnings warnings;
  final bool loading;
  final bool working;
  final VoidCallback onBack;
  final Widget footer;

  const PaymentReviewPage({
    super.key,
    this.isSweep = false,
    required this.data,
    required this.unit,
    this.onUnitTap,
    this.onNote,
    this.onPayjoin,
    this.error,
    this.warnings = (
      feePercent: null,
      providerFeePercent: null,
      slow: false,
      unconfidential: false,
    ),
    this.loading = false,
    this.working = false,
    required this.onBack,
    required this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    final title = isSweep ? copy.coinsSweepTitle : copy.sendTitle;
    if (loading && error == null) {
      return BullPageShell(
        title: title,
        onBack: onBack,
        scrollable: false,
        body: BullDetailsSkeleton(
          loadingLabel: copy.txDetailsLoading,
          actionCount: 1,
        ),
      );
    }
    final adapter = _PaymentReviewDisplay(context, data);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullStepBar(
          labels: [copy.sendRecipient, copy.sendAmount, copy.sendConfirm],
          currentStep: 2,
          semanticLabel: (index, label) => '${index + 1}: $label',
        ),
        const Gap(BullSpacing.lg),
        if (data.recipientSat case final sat?)
          BullAmountHero(
            amount: adapter.magnitude(sat, unit),
            unit: unit.code.toUpperCase(),
            sign: adapter.visible ? BullAmountSign.debit : BullAmountSign.none,
            fiat: adapter.fiat(sat),
            unitTooltip: onUnitTap == null
                ? null
                : unit == BitcoinUnit.sats
                ? copy.amountSwitchToBtc
                : copy.amountSwitchToSats,
            onUnitTap: onUnitTap,
          ),
        if (adapter.entered(data.conversion) case final detail?) ...[
          const Gap(BullSpacing.xs),
          Text(
            detail,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
        ],
        const Gap(BullSpacing.lg),
        BullDetailsTable(
          framed: false,
          items: adapter.facts(onNote: onNote, onPayjoin: onPayjoin),
        ),
        const Gap(BullSpacing.md),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: BullSpacing.sm,
          children: [
            if (warnings.feePercent case final percent?)
              _warning(
                copy.sendHighFeeWarning,
                copy.sendHighFeeWarningDescription(percent.toStringAsFixed(2)),
              ),
            if (warnings.providerFeePercent case final percent?)
              _warning(
                copy.sendHighProviderFeeWarning,
                copy.sendHighProviderFeeWarningDescription(
                  percent.toStringAsFixed(2),
                ),
              ),
            if (warnings.slow)
              _warning(
                copy.sendSlowPaymentWarning,
                copy.sendSlowPaymentWarningDescription,
              ),
            if (warnings.unconfidential)
              _warning(
                copy.sendUnconfidentialLiquidWarning,
                copy.sendUnconfidentialLiquidWarningDescription,
              ),
          ],
        ),
        if (error case (:final body, :final title)) ...[
          const Gap(BullSpacing.md),
          Semantics(
            liveRegion: true,
            child: BullNotice(
              title: title?.localized(copy),
              body: body.localized(copy),
              tone: BullNoticeTone.error,
              tinted: true,
            ),
          ),
        ],
        const Gap(BullSpacing.lg),
      ],
    );
    return BullPageShell(
      title: title,
      onBack: onBack,
      progress: working
          ? Semantics(
              label: copy.txDetailsLoading,
              liveRegion: true,
              child: const BullShimmerLine(
                height: BullSpacing.xxs,
                padding: EdgeInsets.zero,
              ),
            )
          : null,
      body: details,
      footer: footer,
    );
  }

  Widget _warning(String title, String body) => BullNotice(
    title: title,
    body: body,
    tone: BullNoticeTone.warning,
    tinted: true,
  );
}

final class _PaymentReviewDisplay {
  final BuildContext context;
  final PaymentReviewData data;

  const _PaymentReviewDisplay(this.context, this.data);

  BullUiLocalizations get copy => BullUiLocalizations.of(context);

  String get _locale => bullDateLocale(context);

  bool get visible => switch (BullAmountScope.maybeOf(context)?.snapshot) {
    BullAmountSnapshot(isReady: true, hideAmounts: false) => true,
    _ => false,
  };

  String magnitude(int sats, BitcoinUnit unit) => FormatAmount.reviewMagnitude(
    sats,
    unit,
    locale: _locale,
    showAmount: visible,
    hiddenAmount: copy.amountHidden,
  );

  String _sats(int amount, {bool debit = false}) =>
      '${bullSignedAmount(magnitude(amount, BitcoinUnit.sats), visible && debit ? BullAmountSign.debit : BullAmountSign.none)} ${BitcoinUnit.sats.code}';

  String? fiat(int sats) {
    if (data.fiat case (:final currency, :final rate)) {
      final value = FormatAmount.reviewFiat(
        sats,
        currency,
        rate: rate,
        locale: _locale,
        showAmount: visible,
      );
      if (value != null) return '≈ $value';
    }
    return null;
  }

  String? entered(PaymentReviewConversion? conversion) => switch (conversion) {
    (:final enteredText, :final currencyCode, :final quotedAt) when visible =>
      copy.amountEnteredAtRate(
        enteredText,
        currencyCode,
        MaterialLocalizations.of(context).formatTimeOfDay(
          TimeOfDay.fromDateTime(quotedAt.toLocal()),
          alwaysUse24HourFormat: true,
        ),
      ),
    _ => null,
  };

  List<Widget> facts({VoidCallback? onNote, ValueChanged<bool>? onPayjoin}) {
    final unavailable = data.awaitingAmounts ? null : copy.coreScreensUnknown;
    final approximate = data.estimated && visible ? '≈ ' : '';
    final note = data.note ?? '';
    return [
      if (data.walletLabel case final label?) _text(copy.sendFrom, label),
      for (final (index, row) in data.recipients.indexed)
        _identifier(
          data.multipleRecipients
              ? copy.sendToRecipientNumber(index + 1)
              : data.lightning
              ? copy.sendLightningInvoice
              : copy.sendTo,
          row.value,
          amountSat: row.amountSat,
          conversion: row.conversion,
          onOpen: row.onOpen,
          onShare: row.onShare,
          onExplore: row.onExplore,
        ),
      if (data.reference case (:final kind, :final value))
        _identifier(switch (kind) {
          PaymentReviewReferenceKind.swap => copy.sendSwapId,
          PaymentReviewReferenceKind.order => copy.sendReviewOrderNumber,
          PaymentReviewReferenceKind.transfer => copy.sendReviewTransferId,
        }, value),
      if (data.isSelfTransfer)
        _row(copy.sendSelfTransfer, const Icon(BullIcons.check)),
      if (data.payjoin case final enabled?)
        _row(
          copy.sendPayjoinLabel,
          ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: BullSizes.touchTarget,
              minHeight: BullSizes.touchTarget,
            ),
            child: BullSwitch(
              semanticLabel: copy.sendPayjoinLabel,
              value: enabled,
              onChanged: onPayjoin,
            ),
          ),
        ),
      if (onNote != null)
        _row(
          copy.transactionNoteHint,
          _link(
            note.isEmpty ? copy.sendEdit : note,
            note.isEmpty
                ? '${copy.sendEdit}: ${copy.transactionNoteHint}'
                : '${copy.sendEdit}: ${copy.transactionNoteHint}, $note',
            onNote,
          ),
        )
      else if (data.note != null)
        _text(copy.transactionNoteHint, note),
      if (data.selection case (:final count, :final spendableSat))
        _text(
          copy.sendCoinControl,
          copy.coinsSelectedCount(count),
          detail: _sats(spendableSat),
        ),
      if (data.feeSat case final sat?)
        _fees(sat, approximate)
      else
        _text(copy.sendReviewFees, unavailable),
      if (data.estimated)
        _text(copy.sendReviewTotalOutputs, switch (data.preparedOutputSat) {
          final total? => _sats(total),
          null => unavailable,
        }),
      _text(
        data.estimated ? copy.sendReviewEstimatedDebit : copy.sendTotalDebited,
        switch (data.debitSat) {
          final debit? => '$approximate${_sats(debit, debit: true)}',
          null => unavailable,
        },
        detail: switch (data.debitSat) {
          final debit? => fiat(debit),
          null => null,
        },
      ),
    ];
  }

  Widget _identifier(
    String label,
    String value, {
    int? amountSat,
    PaymentReviewConversion? conversion,
    void Function(String title)? onOpen,
    VoidCallback? onShare,
    VoidCallback? onExplore,
  }) {
    final shortened = bullShortIdentifier(value);
    final name = '$label: $shortened';
    final open = onOpen != null
        ? () => onOpen(label)
        : onShare != null || onExplore != null
        ? () => BullIdentifierSheet.show(
            context,
            title: label,
            value: value,
            copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
            copiedMessage: copy.copiedToClipboard,
            shareLabel: onShare == null ? null : copy.txDetailsShare,
            onShare: onShare,
            explorerLabel: onExplore == null ? null : copy.viewerViewInExplorer,
            onExplorer: onExplore,
          )
        : null;
    final link = value.isEmpty
        ? Text(copy.coreScreensUnknown, textAlign: .end)
        : open != null
        ? _link(shortened, name, open)
        : BullCopyValue(
            value: value,
            text: shortened,
            textAlign: .end,
            semanticsLabel: name,
            copiedMessage: copy.copiedToClipboard,
          );
    return _row(
      label,
      amountSat == null
          ? link
          : Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                link,
                BullAmount.signedSats(amountSat, textAlign: .end),
              ],
            ),
      detail: entered(conversion),
    );
  }

  Widget _fees(int amount, String approximate) {
    final label = copy.sendReviewFees;
    final value = _sats(amount, debit: true);
    final text = '$approximate$value';
    return _row(
      label,
      _link(
        text,
        '$label: $text',
        () => BullBottomSheet.show<void>(
          context: context,
          child: BullFeeSheet(
            title: copy.txDetailsFeeDetails,
            rows: [
              for (final fee in data.feeComponents)
                BullFeeLine(
                  label: _feeLabel(fee.kind),
                  value: _sats(fee.sats, debit: true),
                ),
            ],
            total: BullFeeLine(
              label: data.estimated
                  ? copy.sendReviewEstimatedFees
                  : copy.txDetailsTotalFees,
              value: value,
            ),
            explanation: data.estimated
                ? copy.sendReviewPayjoinEstimate
                : copy.txDetailsFeeExplanation,
          ),
        ),
      ),
      detail: _feePriority,
    );
  }

  String? get _feePriority {
    if (data.feePriority case (:final priority, :final satPerVbyte)) {
      final rate = satPerVbyte
          ?.toStringAsFixed(3)
          .replaceFirst(RegExp(r'\.?0+$'), '');
      return [
        switch (priority) {
          PaymentReviewPriority.fastest => copy.sendFastFee,
          PaymentReviewPriority.economic => copy.sendEconomyFee,
          PaymentReviewPriority.slow => copy.feePrioritySlow,
          PaymentReviewPriority.custom => copy.sendFeeCustom,
        },
        switch (priority) {
          PaymentReviewPriority.fastest => copy.sendFeeTimeFast,
          PaymentReviewPriority.economic =>
            copy.sendEstimatedDelivery10to30Minutes,
          PaymentReviewPriority.slow => copy.sendEstimatedDeliveryHours,
          PaymentReviewPriority.custom => '',
        },
        if (rate != null) '$rate ${copy.sendReviewRateUnit}',
      ].where((part) => part.isNotEmpty).join(' · ');
    }
    return null;
  }

  String _feeLabel(PaymentReviewFeeKind kind) => switch (kind) {
    PaymentReviewFeeKind.network => copy.sendNetworkFees,
    PaymentReviewFeeKind.lockup => copy.txDetailsLockupNetworkFee,
    PaymentReviewFeeKind.claim => copy.transactionLabelReceiveNetworkFee,
    PaymentReviewFeeKind.server => copy.transactionLabelServerNetworkFees,
    PaymentReviewFeeKind.service => copy.transactionDetailLabelTransferFee,
    PaymentReviewFeeKind.original => copy.sendReviewOriginalFee,
    PaymentReviewFeeKind.sender => copy.sendReviewSenderFee,
  };

  Widget _text(String label, String? value, {String? detail}) => _row(
    label,
    value == null ? const BullShimmerLine() : Text(value, textAlign: .end),
    detail: value == null ? null : detail,
  );

  Widget _row(String label, Widget value, {String? detail}) =>
      BullDetailsTableItem(
        label: label,
        mutedLabel: true,
        displayWidget: detail == null
            ? value
            : Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  value,
                  Text(detail, textAlign: .end),
                ],
              ),
      );

  Widget _link(String text, String semanticsLabel, VoidCallback onTap) =>
      BullTextLink(
        text: text,
        semanticsLabel: semanticsLabel,
        textAlign: .end,
        onTap: onTap,
      );
}
