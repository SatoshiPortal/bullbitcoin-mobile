import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/steps.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeQuoteReviewPage;

/// Confirmation is enabled only for a live quote with chosen spend options.
class QuoteReviewView extends StatelessWidget {
  final String title;
  final List<(String, String)> rows;
  final DateTime? deadline;
  final String? refreshLabel;
  final List<Widget> details;

  /// Under the summary and its caption, such as the fee options.
  final Widget? links;

  /// A choice about how the total is sent (payjoin), right under it.
  final Widget? afterTotal;
  final bool canConfirm;
  final QuoteStatus status;
  final VoidCallback onConfirm;
  final VoidCallback onRetry;
  final VoidCallback onBack;
  final Widget? hero;
  final String? orderReference;
  final String? notice;
  final (String, String)? total;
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
    this.links,
    this.afterTotal,
    this.canConfirm = true,
    this.hero,
    this.orderReference,
    this.notice,
    this.total,
    this.confirmLabel,
  });

  @override
  Widget build(BuildContext context) => ExchangeQuoteReviewPage(
    title: title,
    rows: rows,
    onConfirm: onConfirm,
    onRetry: onRetry,
    onBack: onBack,
    deadline: deadline,
    refreshLabel: refreshLabel,
    details: details,
    links: links,
    afterTotal: afterTotal,
    canConfirm: status is QuoteLive && canConfirm,
    busy: status is QuoteRefreshing || status is QuoteRetrying,
    unavailable: status is QuoteUnavailable,
    hero: hero,
    orderReference: orderReference,
    notice: notice,
    total: total,
    confirmLabel: confirmLabel,
  );
}
