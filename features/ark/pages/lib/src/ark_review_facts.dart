import 'package:bull_ui/bull_ui.dart';

import 'ark_amount_text.dart';
import 'ark_fiat.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

class ArkPaymentReviewSummary extends StatelessWidget {
  final BigInt netSats;
  final ArkFiat? fiat;
  final String? destination;

  /// The user's own wallet that [destination] belongs to, shown instead of it.
  final String? toWallet;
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
    this.toWallet,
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
    String debit(BigInt sats) => hidden
        ? loc.arkHiddenAmount
        : bullSignedAmount(
            loc.arkWalletBalance(arkSatsMagnitude(context, sats)),
            sats == BigInt.zero ? BullAmountSign.none : BullAmountSign.debit,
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
            if (toWallet case final wallet?)
              ArkReviewRow(label: loc.arkToLabel, value: wallet)
            else if (destination case final value?)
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
              total: debit(feeSats),
              title: loc.arkTxDetailsFeeDetails,
              totalLabel: loc.arkTxDetailsTotalFees,
              lines: [(label: loc.arkNetworkFees, value: debit(feeSats))],
              explanation: loc.arkTxDetailsFeeExplanation,
            ),
            ArkReviewRow(
              label: loc.arkSendTotalDebited,
              value: debit(totalDebitSats),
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
    final text = bullShortIdentifier(value);
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: BullCopyValue(
        value: value,
        text: text,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $text',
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
    final text = bullShortIdentifier(address);
    return BullDetailsTableItem(
      label: label,
      mutedLabel: true,
      displayWidget: BullTextLink(
        text: text,
        textAlign: TextAlign.end,
        semanticsLabel: '$label: $text',
        copyValue: address,
        copiedMessage: copiedMessage,
        onLongPressHint: copyLabel,
        onTap: () => BullIdentifierSheet.show(
          context,
          title: label,
          value: address,
          copyLabel: copyLabel,
          copiedMessage: copiedMessage,
          shareLabel: shareLabel,
          onShare: onShare,
          explorerLabel: explorerLabel,
          onExplorer: onExplorer,
        ),
      ),
    );
  }
}

class ArkReviewFeeRow extends StatelessWidget {
  final String label;
  final String value;
  final String total;
  final String title;
  final String totalLabel;
  final List<({String label, String value})> lines;
  final String explanation;

  const ArkReviewFeeRow({
    super.key,
    required this.label,
    required this.value,
    required this.total,
    required this.title,
    required this.totalLabel,
    required this.lines,
    required this.explanation,
  });

  @override
  Widget build(BuildContext context) => BullDetailsTableItem(
    label: label,
    mutedLabel: true,
    displayWidget: BullTextLink(
      text: value,
      textAlign: TextAlign.end,
      semanticsLabel: '$label: $value',
      onTap: () => BullBottomSheet.show<void>(
        context: context,
        child: BullFeeSheet(
          title: title,
          rows: [
            for (final line in lines)
              BullFeeLine(label: line.label, value: line.value),
          ],
          total: BullFeeLine(label: totalLabel, value: total),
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
