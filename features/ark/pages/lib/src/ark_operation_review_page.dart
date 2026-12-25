import 'package:bull_ui/bull_ui.dart';

import 'ark_l10n.dart' show arkLocalizationsOf;

final class ArkOperationReviewData {
  final bool isPayment;
  final bool loading;
  final bool unavailable;
  final bool canConfirm;
  final String? failure;
  final List<Widget> rows;

  const ArkOperationReviewData({
    required this.isPayment,
    required this.loading,
    required this.unavailable,
    required this.canConfirm,
    required this.failure,
    required this.rows,
  });
}

class ArkOperationReviewPage extends StatelessWidget {
  final ArkOperationReviewData data;
  final List<Widget> header;
  final VoidCallback onBack;
  final VoidCallback? onRetry;
  final VoidCallback? onConfirm;

  const ArkOperationReviewPage({
    super.key,
    required this.data,
    required this.header,
    required this.onBack,
    required this.onRetry,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final failure =
        data.failure ?? (data.unavailable ? loc.arkUnavailable : null);
    final (label, action) = switch ((onConfirm, onRetry)) {
      (final confirm?, _) => (loc.arkConfirm, data.canConfirm ? confirm : null),
      (null, final retry?) => (loc.arkReview, retry),
      _ => (null, null),
    };
    return BullPageShell(
      title: data.isPayment ? loc.arkSend : loc.arkReview,
      onBack: onBack,
      scrollable: !data.loading,
      body: data.loading
          ? BullDetailsSkeleton(loadingLabel: loc.arkLoading, actionCount: 1)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (failure != null)
                  BullNotice(
                    body: failure,
                    tone: BullNoticeTone.error,
                    tinted: true,
                  ),
                ...header,
                if (data.rows.isNotEmpty)
                  BullDetailsTable(framed: false, items: data.rows),
              ],
            ),
      footer: label == null || data.loading
          ? null
          : BullActionStack(
              primary: BullStackAction(label: label, onPressed: action),
            ),
    );
  }
}
