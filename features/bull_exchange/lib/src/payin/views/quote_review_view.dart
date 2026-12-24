import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/steps.dart';
import 'package:exchange_pages/exchange_pages.dart' show ExchangeReviewPage;

import '../../exchange_l10n.dart';

/// Confirmation is enabled only for a live quote with chosen spend options.
class QuoteReviewView extends StatelessWidget {
  final String title;
  final List<(String, String)> rows;
  final DateTime? deadline;
  final String? refreshLabel;
  final List<Widget> details;
  final bool canConfirm;
  final QuoteStatus status;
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

  const QuoteReviewView({
    super.key,
    required this.title,
    required this.rows,
    required this.status,
    required this.onConfirm,
    required this.onRetry,
    required this.onBack,
    this.deadline,
    this.refreshLabel,
    this.details = const [],
    this.canConfirm = true,
    this.hero,
    this.orderReference,
    this.notice,
    this.total,
    this.confirmLabel,
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final busy = status is QuoteRefreshing || status is QuoteRetrying;
    final unavailable = status is QuoteUnavailable;
    final confirm = BullStackAction(
      label: confirmLabel ?? loc.sellConfirmPayment,
      onPressed: status is QuoteLive && canConfirm ? onConfirm : null,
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
