import 'package:bull_ui/bull_ui.dart';

final class ArkOperationReviewData {
  final bool loading;
  final bool unavailable;
  final bool canConfirm;
  final String? failure;
  final List<Widget> rows;

  const ArkOperationReviewData({
    required this.loading,
    required this.unavailable,
    required this.canConfirm,
    required this.failure,
    required this.rows,
  });
}

final class ArkOperationReviewCopy {
  final String confirm;
  final String title;
  final String review;
  final String unavailable;
  final String loadingLabel;

  const ArkOperationReviewCopy({
    required this.confirm,
    required this.title,
    required this.review,
    required this.unavailable,
    required this.loadingLabel,
  });
}

class ArkOperationReviewPage extends StatelessWidget {
  final ArkOperationReviewData data;
  final ArkOperationReviewCopy copy;
  final List<Widget> header;
  final VoidCallback onBack;
  final VoidCallback? onRetry;
  final VoidCallback? onConfirm;

  const ArkOperationReviewPage({
    super.key,
    required this.data,
    required this.copy,
    required this.header,
    required this.onBack,
    required this.onRetry,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final failure =
        data.failure ?? (data.unavailable ? copy.unavailable : null);
    final (label, action) = switch ((onConfirm, onRetry)) {
      (final confirm?, _) => (copy.confirm, data.canConfirm ? confirm : null),
      (null, final retry?) => (copy.review, retry),
      _ => (null, null),
    };
    return BullPageShell(
      title: copy.title,
      onBack: onBack,
      scrollable: !data.loading,
      body: data.loading
          ? BullDetailsSkeleton(loadingLabel: copy.loadingLabel, actionCount: 1)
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
