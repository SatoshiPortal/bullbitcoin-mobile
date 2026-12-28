import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_review_page.dart';

/// Confirmation is enabled only for a live quote with chosen spend options.
final class ExchangeQuoteReviewPage extends StatelessWidget {
  final String title;
  final List<(String, String)> rows;
  final DateTime? deadline;
  final String? refreshLabel;
  final List<Widget> details;

  /// Under the summary, first: links to how the order is sent, such as its
  /// advanced settings.
  final Widget? links;

  /// Right under [total], such as the payjoin switch: a choice about how
  /// that amount is sent.
  final Widget? afterTotal;
  final bool canConfirm;
  final bool busy;
  final bool unavailable;
  final VoidCallback onConfirm;
  final VoidCallback onRetry;
  final VoidCallback onBack;
  final Widget? hero;
  final String? orderReference;
  final String? notice;

  /// The last row, in bold: what the order costs in all (prototype
  /// `ex-buy-review` "You pay").
  final (String, String)? total;

  /// The confirm button; Confirm payment by default.
  final String? confirmLabel;

  const ExchangeQuoteReviewPage({
    super.key,
    required this.title,
    required this.rows,
    required this.onConfirm,
    required this.onRetry,
    required this.onBack,
    this.deadline,
    this.refreshLabel,
    this.details = const [],
    this.links,
    this.afterTotal,
    this.canConfirm = true,
    this.busy = false,
    this.unavailable = false,
    this.hero,
    this.orderReference,
    this.notice,
    this.total,
    this.confirmLabel,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final confirm = BullStackAction(
      label: confirmLabel ?? loc.sellConfirmPayment,
      onPressed: canConfirm ? onConfirm : null,
    );
    return ExchangeReviewPage(
      title: title,
      onBack: onBack,
      busy: busy,
      hero: hero,
      rows: [
        for (final (label, value) in rows)
          BullDetailsTableItem(
            label: label,
            displayValue: value,
            mutedLabel: true,
            singleLineLabel: true,
          ),
        ...details,
        if (orderReference case final number?)
          BullDetailsTableItem(
            label: loc.sellOrderNumber,
            mutedLabel: true,
            singleLineLabel: true,
            displayWidget: BullCopyValue(
              value: number,
              text: bullShortIdentifier(number),
              textAlign: TextAlign.end,
              semanticsLabel:
                  '${loc.sellOrderNumber}: ${bullShortIdentifier(number)}',
              copiedMessage: loc.copiedToClipboard,
            ),
          ),
        if (total case (final label, final value))
          BullDetailsTableItem(
            label: label,
            displayValue: value,
            emphasized: true,
            singleLineLabel: true,
          ),
        ?afterTotal,
      ],
      // Prototype `ex-buy-review`: how long the price holds, under the rows.
      caption: switch ((deadline, refreshLabel)) {
        (final due?, final label?) => Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(label),
            BullCountdown(
              until: due,
              textStyle: context.bullType.caption.copyWith(
                color: context.bull.text,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        _ => null,
      },
      below: [
        ?links,
        if (notice case final message?)
          BullNotice(body: message, tone: BullNoticeTone.error),
        if (unavailable)
          BullNotice(
            body: loc.exchangeQuoteUnavailableError,
            tone: BullNoticeTone.error,
          ),
      ],
      action: unavailable
          ? BullStackAction(label: loc.retry, onPressed: onRetry)
          : confirm,
      secondary: [if (unavailable) confirm],
    );
  }
}
