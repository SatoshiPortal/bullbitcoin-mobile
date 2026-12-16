import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/steps.dart';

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
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final busy = status is QuoteRefreshing || status is QuoteRetrying;
    final unavailable = status is QuoteUnavailable;
    final confirm = BullStackAction(
      label: loc.sellConfirmPayment,
      onPressed: status is QuoteLive && canConfirm ? onConfirm : null,
    );
    return BullPageShell(
      title: title,
      onBack: onBack,
      progress: BullFadingLinearProgress(
        height: 3,
        trigger: busy,
        backgroundColor: context.bull.background,
        foregroundColor: context.bull.primary,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hero case final headline?) ...[
            headline,
            const Gap(BullSpacing.lg),
          ],
          BullDetailsTable(
            framed: false,
            items: [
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
              for (final (label, value) in rows)
                BullDetailsTableItem(
                  label: label,
                  displayValue: value,
                  mutedLabel: true,
                  singleLineLabel: true,
                ),
              ...details,
              if ((deadline, refreshLabel) case (final due?, final label?))
                BullDetailsTableItem(
                  label: label,
                  mutedLabel: true,
                  displayWidget: BullCountdown(until: due),
                ),
            ],
          ),
          if (notice case final message?)
            BullNotice(
              body: message,
              tone: BullNoticeTone.warning,
              tinted: true,
            ),
          if (unavailable)
            BullNotice(
              body: loc.exchangeQuoteUnavailableError,
              tone: BullNoticeTone.error,
              tinted: true,
            ),
        ],
      ),
      footer: BullActionStack(
        primary: unavailable
            ? BullStackAction(label: loc.retry, onPressed: onRetry)
            : confirm,
        secondary: [if (unavailable) confirm],
      ),
    );
  }
}
