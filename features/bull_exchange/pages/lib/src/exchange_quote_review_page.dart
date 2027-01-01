import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Divider;

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_review_page.dart';

typedef ExchangeQuoteReviewValue = ({String label, String value, String? unit});

/// Confirmation is enabled only for a live quote with chosen spend options.
final class ExchangeQuoteReviewPage extends StatelessWidget {
  final String? title;
  final List<ExchangeQuoteReviewValue> rows;
  final DateTime? deadline;
  final String? refreshLabel;
  final List<Widget> details;

  /// Right above the confirm button: links to how the order is sent, such
  /// as its advanced settings. Pinned there, so opening the trade details
  /// never moves them.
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
  final ExchangeQuoteReviewValue? total;

  /// The confirm button; Confirm payment by default.
  final String? confirmLabel;

  /// The less used rows (such as the exchange rate), folded under "See trade
  /// details" under the rows and how long the price holds. When given, the order number moves into the
  /// fold too, after these rows.
  final List<Widget>? tradeDetails;

  const ExchangeQuoteReviewPage({
    super.key,
    this.title,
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
    this.tradeDetails,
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
        for (final row in rows) _valueRow(context, row),
        ...details,
        if (tradeDetails == null) ?_orderNumberRow(context),
        if (total case final value?)
          _valueRow(context, value, emphasized: true),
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
        // Under how long the price holds.
        if (tradeDetails case final folded?)
          _TradeDetails(rows: [...folded, ?_orderNumberRow(context)]),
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
      aboveAction: links,
    );
  }

  Widget _valueRow(
    BuildContext context,
    ExchangeQuoteReviewValue row, {
    bool emphasized = false,
  }) => BullDetailsTableItem(
    label: row.label,
    displayValue: row.unit == null ? row.value : null,
    displayWidget: switch (row.unit) {
      final unit? => BullAmountText(
        amount: row.value,
        unit: unit,
        style: context.bullType.body.copyWith(
          fontWeight: emphasized ? FontWeight.w700 : FontWeight.w500,
          color: context.bull.onSurface,
        ),
        textAlign: TextAlign.end,
      ),
      null => null,
    },
    mutedLabel: !emphasized,
    emphasized: emphasized,
    singleLineLabel: true,
  );

  Widget? _orderNumberRow(BuildContext context) {
    final number = orderReference;
    if (number == null) return null;
    final loc = ExchangeLocalizations.of(context);
    return BullDetailsTableItem(
      label: loc.sellOrderNumber,
      mutedLabel: true,
      singleLineLabel: true,
      displayWidget: BullCopyValue(
        value: number,
        copyLabel: loc.copyDialogButton,
        textAlign: TextAlign.end,
        semanticsLabel: loc.sellOrderNumber,
        copiedMessage: loc.copiedToClipboard,
      ),
    );
  }
}

/// "See trade details": [rows] folded away until the user asks for them.
class _TradeDetails extends StatefulWidget {
  const _TradeDetails({required this.rows});

  final List<Widget> rows;

  @override
  State<_TradeDetails> createState() => _TradeDetailsState();
}

class _TradeDetailsState extends State<_TradeDetails> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullMoreOptionsLink(
        label: ExchangeLocalizations.of(context).exchangeSeeTradeDetails,
        expanded: _open,
        onPressed: () => setState(() => _open = !_open),
      ),
      // The table draws no hairline inside one item: draw its own.
      if (_open)
        for (final row in widget.rows) ...[
          Divider(height: 1, color: context.bull.outlineVariant),
          row,
        ],
    ],
  );
}
