import 'package:bull_ui/bull_ui.dart';

import 'ark_amount_text.dart';
import 'ark_fiat.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

class ArkPaymentReviewSummary extends StatelessWidget {
  final BigInt netSats;
  final ArkFiat? fiat;
  final String? destination;
  final bool isInvoice;
  final BigInt feeSats;
  final BigInt totalDebitSats;
  final bool hidden;
  final VoidCallback onShare;
  final VoidCallback? onExplorer;

  const ArkPaymentReviewSummary({
    super.key,
    required this.netSats,
    required this.fiat,
    required this.destination,
    required this.isInvoice,
    required this.feeSats,
    required this.totalDebitSats,
    required this.hidden,
    required this.onShare,
    this.onExplorer,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    String debit(BigInt sats) =>
        arkSignedSatsText(context, sats, BullAmountSign.debit, hidden: hidden);
    Widget debitValue(BigInt sats, {TextStyle? style}) =>
        arkDebitValue(context, sats, hidden: hidden, style: style);
    BullFeeLine fee(String label, BigInt sats) => BullFeeLine(
      label: label,
      value: debit(sats),
      valueWidget: debitValue(sats),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArkReviewAmount(
          amount: hidden
              ? loc.arkHiddenAmount
              : arkSatsMagnitude(context, netSats),
          unit: loc.arkSatsUnit,
          sign: hidden ? BullAmountSign.none : BullAmountSign.debit,
          fiat: hidden ? null : fiat,
          approximateFiat: true,
        ),
        ArkReviewTable(
          items: [
            ArkReviewRow(label: loc.arkFromLabel, value: loc.arkTitle),
            if (destination case final value?)
              if (isInvoice)
                ArkReviewCopyRow(
                  label: loc.arkToLabel,
                  value: value,
                  copiedMessage: loc.arkCopied,
                )
              else
                ArkReviewAddressRow(
                  label: loc.arkToLabel,
                  address: value,
                  copyLabel: loc.arkCopy,
                  copiedMessage: loc.arkCopied,
                  shareLabel: loc.arkDetailsShare,
                  onShare: onShare,
                  explorerLabel: onExplorer == null
                      ? null
                      : loc.arkDetailsViewInExplorer,
                  onExplorer: onExplorer,
                )
            else
              ArkReviewRow(label: loc.arkToLabel, value: loc.arkUnknown),
            ArkReviewFeeRow(
              label: loc.arkSendReviewFees,
              value: debit(feeSats),
              valueWidget: hidden ? null : debitValue(feeSats),
              total: fee(loc.arkTxDetailsTotalFees, feeSats),
              title: loc.arkTxDetailsFeeDetails,
              lines: [fee(loc.arkNetworkFees, feeSats)],
              explanation: loc.arkTxDetailsFeeExplanation,
            ),
            BullDetailsTableItem(
              label: loc.arkSendTotalDebited,
              mutedLabel: true,
              displayWidget: debitValue(
                totalDebitSats,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w500,
                  color: context.bull.onSurface,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The amount and spacing preceding the facts of a reviewed Ark operation.
class ArkReviewAmount extends StatelessWidget {
  final String amount;
  final String unit;
  final BullAmountSign sign;
  final ArkFiat? fiat;
  final bool approximateFiat;
  final String? status;

  const ArkReviewAmount({
    super.key,
    required this.amount,
    required this.unit,
    required this.sign,
    required this.fiat,
    this.approximateFiat = false,
    this.status,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: BullSpacing.lg),
    child: BullAmountHero(
      amount: amount,
      unit: unit,
      sign: sign,
      fiat: fiat?.text(context, approximate: approximateFiat),
      status: status,
    ),
  );
}

/// The unframed table on an Ark payment review.
class ArkReviewTable extends StatelessWidget {
  final List<Widget> items;

  const ArkReviewTable({super.key, required this.items});

  @override
  Widget build(BuildContext context) =>
      BullDetailsTable(framed: false, items: items);
}

class ArkReviewRow extends StatelessWidget {
  final String label;
  final String value;

  const ArkReviewRow({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) =>
      BullDetailsTableItem(label: label, displayValue: value, mutedLabel: true);
}

class ArkReviewCopyRow extends StatelessWidget {
  final String label;
  final String value;
  final String copiedMessage;

  const ArkReviewCopyRow({
    super.key,
    required this.label,
    required this.value,
    required this.copiedMessage,
  });

  @override
  Widget build(BuildContext context) {
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: BullCopyValue(
        value: value,
        copyLabel: arkLocalizationsOf(context).arkCopy,
        textAlign: TextAlign.end,
        semanticsLabel: label,
        copiedMessage: copiedMessage,
      ),
    );
  }
}

class ArkReviewAddressRow extends StatelessWidget {
  final String label;
  final String address;
  final String copyLabel;
  final String copiedMessage;
  final String shareLabel;
  final VoidCallback onShare;
  final String? explorerLabel;
  final VoidCallback? onExplorer;

  const ArkReviewAddressRow({
    super.key,
    required this.label,
    required this.address,
    required this.copyLabel,
    required this.copiedMessage,
    required this.shareLabel,
    required this.onShare,
    this.explorerLabel,
    this.onExplorer,
  });

  @override
  Widget build(BuildContext context) {
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: BullValueLink(
        value: address,
        textAlign: TextAlign.end,
        semanticsLabel: label,
        copiedMessage: copiedMessage,
        copyLabel: copyLabel,
        actions: [
          if ((explorerLabel, onExplorer) case (final title?, final action?))
            BullValueAction(label: title, onPressed: action),
          BullValueAction(label: shareLabel, onPressed: onShare),
        ],
      ),
    );
  }
}

class ArkReviewFeeRow extends StatelessWidget {
  final String label;
  final String value;
  final Widget? valueWidget;
  final BullFeeLine total;
  final String title;
  final List<BullFeeLine> lines;
  final String explanation;

  const ArkReviewFeeRow({
    super.key,
    required this.label,
    required this.value,
    this.valueWidget,
    required this.total,
    required this.title,
    required this.lines,
    required this.explanation,
  });

  @override
  Widget build(BuildContext context) => BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    displayWidget: BullTextLink(
      text: value,
      textWidget: valueWidget,
      textAlign: TextAlign.end,
      semanticsLabel: '$label: $value',
      onTap: () => BullBottomSheet.show<void>(
        context: context,
        child: BullFeeSheet(
          title: title,
          rows: lines,
          total: total,
          explanation: explanation,
        ),
      ),
    ),
  );
}

/// The confirmation's rows, each followed by a thin line, as in the app.
class ArkReviewFacts extends StatelessWidget {
  final List<Widget> children;

  const ArkReviewFacts({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, child) in children.indexed) ...[
        if (index > 0)
          Container(height: 1, color: context.bull.secondaryFixedDim),
        child,
      ],
      Container(height: 1, color: context.bull.secondaryFixedDim),
    ],
  );
}

/// One row: a muted label left, the value right, in the app's styles.
class ArkReviewFact extends StatelessWidget {
  final String label;
  final String value;

  /// A smaller line under the value, such as its fiat equivalent.
  final String? detail;

  const ArkReviewFact({
    super.key,
    required this.label,
    required this.value,
    this.detail,
  });

  @override
  Widget build(BuildContext context) => BullConfirmationRow(
    title: label,
    details: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        BullText(
          value,
          style: context.bullType.body
              .copyWith(fontWeight: FontWeight.w500)
              .copyWith(color: context.bull.secondary),
          textAlign: TextAlign.end,
        ),
        if (detail case final text?)
          BullText(
            text,
            style: context.bullType.caption.copyWith(
              color: context.bull.secondary,
            ),
            textAlign: TextAlign.end,
          ),
      ],
    ),
  );
}
