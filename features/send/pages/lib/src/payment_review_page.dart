import '../generated/l10n/send_localizations.dart' show SendLocalizations;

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
  List<BullValueAction> actions,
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

  /// The swap provider's rate in percent units (0.25 is 0.25%), named on the
  /// service fee line. Null when the payment carries no rate.
  final double? providerFeePercent;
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
  final bool swapFeeSheet;
  final bool lightningSwapExplanation;

  const PaymentReviewData({
    required this.recipientSat,
    required this.debitSat,
    required this.feeSat,
    required this.recipients,
    this.preparedOutputSat,
    required this.estimated,
    required this.feeComponents,
    this.providerFeePercent,
    this.feePriority,
    this.walletLabel,
    required this.lightning,
    required this.multipleRecipients,
    this.reference,
    required this.isSelfTransfer,
    this.payjoin,
    this.note,
    this.selection,
    this.conversion,
    this.fiat,
    required this.awaitingAmounts,
    required this.swapFeeSheet,
    required this.lightningSwapExplanation,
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
    final copy = SendLocalizations.of(context);
    return sendReviewAction(switch (kind) {
      .confirm => copy.sendConfirm,
      .sending => copy.sendSending,
      .broadcast => copy.sendBroadcastTransaction,
    }, onPressed);
  }
}

BullAmountHero sendReviewHero({
  required String amount,
  required String unit,
  required bool hidden,
  required String? fiat,
  required String? unitTooltip,
  required VoidCallback? onUnitTap,
}) => BullAmountHero(
  amount: amount,
  unit: unit,
  sign: hidden ? BullAmountSign.none : BullAmountSign.debit,
  fiat: fiat,
  unitTooltip: unitTooltip,
  onUnitTap: onUnitTap,
);

Widget sendReviewAction(String label, VoidCallback? onPressed) =>
    BullActionStack(
      primary: BullStackAction(label: label, onPressed: onPressed),
    );

/// [emphasized] marks a total: bold label and bold value.
Widget sendReviewRow(
  String label,
  Widget value, {
  String? detail,
  Widget? detailWidget,
  bool emphasized = false,
}) => BullDetailsTableItem(
  label: label,
  mutedLabel: true,
  emphasized: emphasized,
  displayWidget: detail == null && detailWidget == null
      ? value
      : Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            value,
            if (detailWidget case final child?)
              child
            else if (detail case final text?)
              Text(text, textAlign: .end),
          ],
        ),
);

Widget sendReviewText(
  String label,
  String? value, {
  String? detail,
  bool emphasized = false,
}) => sendReviewRow(
  label,
  value == null
      ? const BullShimmerLine()
      : Text(
          value,
          textAlign: .end,
          style: emphasized
              ? const TextStyle(fontWeight: FontWeight.w700)
              : null,
        ),
  detail: value == null ? null : detail,
  emphasized: emphasized,
);

Widget sendReviewLink(
  String text,
  String semanticsLabel,
  VoidCallback onTap, {
  String? copyValue,
  String? copiedMessage,
  Widget? textWidget,
}) => BullTextLink(
  text: text,
  textWidget: textWidget,
  semanticsLabel: semanticsLabel,
  textAlign: .end,
  copyValue: copyValue,
  copiedMessage: copiedMessage,
  onTap: onTap,
);

Widget sendReviewFeeRow(
  BuildContext context, {
  required String label,
  required BullFeeSheet? sheet,
  String? detail,
  Widget? amountWidget,
  bool approximate = false,
  String? unavailable,
}) {
  if (sheet == null) return sendReviewText(label, unavailable);
  final text = approximate ? '≈ ${sheet.total.value}' : sheet.total.value;
  return sendReviewRow(
    label,
    sendReviewLink(
      text,
      '$label: $text',
      () => BullBottomSheet.show<void>(context: context, child: sheet),
      textWidget: amountWidget,
    ),
    detail: detail,
  );
}

/// Payment review chrome shared by Send and the atlas. The caller resolves the
/// facts, current action (including external signing), and recovery messages.
class PaymentReviewPage extends StatelessWidget {
  final bool isSweep;
  final PaymentReviewData data;
  final BitcoinUnit unit;
  final VoidCallback? onUnitTap;
  final Widget? note;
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
    this.note,
    this.onPayjoin,
    required this.onBack,
    required this.footer,
    this.error,
    required this.warnings,
    required this.loading,
    required this.working,
  });

  @override
  Widget build(BuildContext context) {
    final copy = SendLocalizations.of(context);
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
    final review = _PaymentReviewDisplay(context, data);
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
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // No step bar: the review follows the prototype (`#s-review`).
          const Gap(BullSpacing.md),
          if (data.recipientSat case final sats?)
            sendReviewHero(
              amount: review.magnitude(sats, unit),
              unit: unit.code.toUpperCase(),
              hidden: !review.visible,
              fiat: review.fiat(sats),
              unitTooltip: onUnitTap == null
                  ? null
                  : (unit == BitcoinUnit.sats
                        ? copy.amountSwitchToBtc
                        : copy.amountSwitchToSats),
              onUnitTap: onUnitTap,
            ),
          if (review.entered(data.conversion) case final detail?) ...[
            const Gap(BullSpacing.xs),
            Text(
              detail,
              style: context.bullType.body.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ],
          if (note case final field?) ...[const Gap(BullSpacing.md), field],
          const Gap(BullSpacing.lg),
          BullDetailsTable(
            framed: false,
            items: review.facts(
              showSavedNote: note == null,
              onPayjoin: onPayjoin,
            ),
          ),
          // Attached to the total it is about, including the spacing of an empty notice group.
          const Gap(BullSpacing.xs),
          _reviewWarnings(copy, warnings),
          if (error case (:final title, :final body)) ...[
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
      ),
      footer: footer,
    );
  }
}

Widget _reviewWarnings(
  SendLocalizations copy,
  PaymentReviewWarnings warnings,
) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  spacing: BullSpacing.sm,
  children: [
    if (warnings.providerFeePercent case final percent?)
      BullNotice(
        title: copy.sendHighProviderFeeWarning,
        body: copy.sendHighProviderFeeWarningDescription(
          percent.toStringAsFixed(2),
        ),
        tone: BullNoticeTone.error,
      ),
    if (warnings.feePercent case final percent?)
      BullNotice(
        title: copy.sendHighFeeWarning,
        body: copy.sendHighFeeWarningDescription(percent.toStringAsFixed(2)),
        tone: BullNoticeTone.error,
      ),
    if (warnings.slow)
      BullNotice(
        title: copy.sendSlowPaymentWarning,
        body: copy.sendSlowPaymentWarningDescription,
        tone: BullNoticeTone.warning,
      ),
    if (warnings.unconfidential)
      BullNotice(
        title: copy.sendUnconfidentialLiquidWarning,
        body: copy.sendUnconfidentialLiquidWarningDescription,
        tone: BullNoticeTone.warning,
      ),
  ],
);

final class _PaymentReviewDisplay {
  final BuildContext context;
  final PaymentReviewData data;

  const _PaymentReviewDisplay(this.context, this.data);

  SendLocalizations get copy => SendLocalizations.of(context);

  bool get visible => switch (BullAmountScope.maybeOf(context)?.snapshot) {
    BullAmountSnapshot(isReady: true, hideAmounts: false) => true,
    _ => false,
  };

  String magnitude(int sats, BitcoinUnit unit) => FormatAmount.reviewMagnitude(
    sats,
    unit,
    locale: bullDateLocale(context),
    showAmount: visible,
    hiddenAmount: copy.amountHidden,
  );

  String money(int sats, {bool debit = false}) =>
      '${_signedMagnitude(sats, debit: debit)} ${BitcoinUnit.sats.code}';

  String _signedMagnitude(int sats, {required bool debit}) => bullSignedAmount(
    magnitude(sats, BitcoinUnit.sats),
    visible && debit ? BullAmountSign.debit : BullAmountSign.none,
  );

  Widget _moneyValue(
    int sats, {
    bool debit = false,
    bool approximate = false,
    TextStyle? style,
  }) {
    final prefix = approximate && visible ? '≈ ' : '';
    final label = '$prefix${money(sats, debit: debit)}';
    return visible
        ? BullAmountText(
            amount: '$prefix${_signedMagnitude(sats, debit: debit)}',
            unit: BitcoinUnit.sats.code,
            semanticsLabel: label,
            textAlign: TextAlign.end,
            style: style,
          )
        : Text(label, textAlign: TextAlign.end, style: style);
  }

  BullFeeLine _feeLine(String label, int sats) => BullFeeLine(
    label: label,
    value: money(sats, debit: true),
    valueWidget: _moneyValue(sats, debit: true),
    detail: fiat(sats),
  );

  String? fiat(int sats) {
    if (data.fiat case (:final currency, :final rate)) {
      final value = FormatAmount.reviewFiat(
        sats,
        currency,
        rate: rate,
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

  Widget _identifier(
    String label,
    String value, {
    PaymentReviewRecipient? recipient,
  }) {
    final actions = recipient?.actions ?? const <BullValueAction>[];
    final copyLabel = MaterialLocalizations.of(context).copyButtonLabel;
    final link = value.isEmpty
        ? Text(copy.coreScreensUnknown, textAlign: .end)
        : actions.isEmpty
        ? BullCopyValue(
            value: value,
            copyLabel: copyLabel,
            textAlign: .end,
            semanticsLabel: label,
            copiedMessage: copy.copiedToClipboard,
          )
        : BullValueLink(
            value: value,
            copyLabel: copyLabel,
            textAlign: .end,
            semanticsLabel: label,
            copiedMessage: BullUiLocalizations.of(context).copiedToClipboard,
            actions: actions,
          );
    return sendReviewRow(label, switch (recipient?.amountSat) {
      final sats? => Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          link,
          BullAmount.signedSats(sats, textAlign: .end),
        ],
      ),
      null => link,
    }, detail: entered(recipient?.conversion));
  }

  List<Widget> facts({
    bool showSavedNote = true,
    ValueChanged<bool>? onPayjoin,
  }) {
    final unavailable = data.awaitingAmounts ? null : copy.coreScreensUnknown;
    final approximate = data.estimated && visible;
    final note = data.note ?? '';
    final debit = data.debitSat;
    return [
      if (data.walletLabel case final wallet?)
        sendReviewText(copy.sendFrom, wallet),
      for (final (i, row) in data.recipients.indexed)
        _identifier(
          data.multipleRecipients
              ? copy.sendToRecipientNumber(i + 1)
              : data.lightning
              ? copy.sendLightningInvoice
              : copy.sendTo,
          row.value,
          recipient: row,
        ),
      if (data.reference case (:final kind, :final value))
        _identifier(switch (kind) {
          .swap => copy.sendSwapId,
          .order => copy.sendReviewOrderNumber,
          .transfer => copy.sendReviewTransferId,
        }, value),
      if (data.isSelfTransfer)
        BullDetailsTableItem(
          label: copy.sendSelfTransfer,
          mutedLabel: true,
          displayWidget: const Icon(BullIcons.check),
        ),
      if (data.payjoin case final enabled?)
        BullDetailsTableItem(
          label: copy.sendPayjoinLabel,
          mutedLabel: true,
          displayWidget: ConstrainedBox(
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
      if (showSavedNote && data.note != null)
        sendReviewText(copy.transactionNoteHint, note),
      if (data.selection case (:final count, :final spendableSat))
        sendReviewRow(
          copy.sendCoinControl,
          Text(copy.coinsSelectedCount(count), textAlign: TextAlign.end),
          detailWidget: _moneyValue(spendableSat),
        ),
      sendReviewFeeRow(
        context,
        label: copy.sendReviewFees,
        sheet: switch (data.feeSat) {
          final fee? => _feeSheet(fee),
          null => null,
        },
        approximate: approximate,
        amountWidget: switch (data.feeSat) {
          final fee? when visible => _moneyValue(
            fee,
            debit: true,
            approximate: approximate,
          ),
          _ => null,
        },
        unavailable: unavailable,
        detail: switch ((_feeDetail, data.feeSat)) {
          (final detail?, _) => detail,
          (null, final fee?) => fiat(fee),
          _ => null,
        },
      ),
      if (data.estimated)
        if (data.preparedOutputSat case final total?)
          sendReviewRow(copy.sendReviewTotalOutputs, _moneyValue(total))
        else
          sendReviewText(copy.sendReviewTotalOutputs, unavailable),
      sendReviewRow(
        data.estimated
            ? copy.sendReviewEstimatedTotalToSend
            : copy.sendReviewTotalToSend,
        debit == null
            ? (unavailable == null
                  ? const BullShimmerLine()
                  : Text(unavailable, textAlign: TextAlign.end))
            : _moneyValue(
                debit,
                debit: true,
                approximate: approximate,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
        detail: debit == null ? null : fiat(debit),
        emphasized: true,
      ),
    ];
  }

  BullFeeSheet _feeSheet(int fee) {
    final explanation = switch ((
      data.debitSat,
      data.walletLabel,
      data.recipientSat,
    )) {
      (final debit?, final wallet?, final credit?)
          when data.lightningSwapExplanation =>
        copy.sendReviewSwapFeeExplanation(money(debit), wallet, money(credit)),
      _ => copy.txDetailsFeeExplanation,
    };
    final providerFeeRate = FormatAmount.percent(
      data.providerFeePercent,
      locale: bullDateLocale(context),
    );
    return BullFeeSheet(
      title: copy.txDetailsFeeDetails,
      rows: [
        for (final row in data.feeComponents)
          _feeLine(switch (row.kind) {
            .network => copy.sendNetworkFees,
            .lockup => copy.sendReviewSendNetworkFee,
            .claim => copy.transactionLabelReceiveNetworkFee,
            .server => copy.transactionLabelServerNetworkFees,
            .service => switch (providerFeeRate) {
              final rate? => copy.transactionDetailLabelTransferFeeWithRate(
                rate,
              ),
              null => copy.transactionDetailLabelTransferFee,
            },
            .original => copy.sendReviewOriginalFee,
            .sender => copy.sendReviewSenderFee,
          }, row.sats),
      ],
      total: _feeLine(
        data.estimated
            ? copy.sendReviewEstimatedFees
            : data.swapFeeSheet
            ? copy.sendReviewTotalFee
            : copy.txDetailsTotalFees,
        fee,
      ),
      explanation: data.estimated
          ? copy.sendReviewPayjoinEstimate
          : explanation,
      closeLabel: data.swapFeeSheet ? copy.sendClose : null,
    );
  }

  String? get _feeDetail {
    if (data.feePriority case (:final priority, :final satPerVbyte)) {
      final (name, time) = switch (priority) {
        .fastest => (copy.sendFastFee, copy.sendFeeTimeFast),
        .economic => (
          copy.sendEconomyFee,
          copy.sendEstimatedDelivery10to30Minutes,
        ),
        .slow => (copy.feePrioritySlow, copy.sendEstimatedDeliveryHours),
        .custom => (copy.sendFeeCustom, ''),
      };
      final rate = satPerVbyte
          ?.toStringAsFixed(3)
          .replaceFirst(RegExp(r'\.?0+$'), '');
      return [
        name,
        time,
        if (rate != null) '$rate ${copy.sendSatsPerVB}',
      ].where((item) => item.isNotEmpty).join(' · ');
    }
    return null;
  }
}
