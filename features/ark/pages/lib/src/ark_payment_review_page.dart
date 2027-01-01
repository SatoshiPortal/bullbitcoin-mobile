import 'package:bull_ui/bull_ui.dart';

import 'ark_l10n.dart' show arkLocalizationsOf;

/// The Ark quote review and submission placeholder, after payment entry.
final class ArkPaymentReviewPage extends StatelessWidget {
  final bool submitting;
  final bool unavailable;
  final List<Widget> review;
  final VoidCallback onBack;
  final VoidCallback onRetry;
  final VoidCallback? onConfirm;

  const ArkPaymentReviewPage({
    super.key,
    this.submitting = false,
    this.unavailable = false,
    required this.review,
    required this.onBack,
    required this.onRetry,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    if (submitting) {
      return BullPageShell(
        title: loc.arkSend,
        onBack: onBack,
        scrollable: false,
        body: BullDetailsSkeleton(loadingLabel: loc.arkLoading, actionCount: 1),
      );
    }
    return BullPageShell(
      title: loc.arkSend,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (unavailable)
            BullNotice(
              body: loc.arkUnavailable,
              tone: BullNoticeTone.error,
              tinted: true,
            ),
          ...review,
        ],
      ),
      footer: switch ((unavailable, review.isNotEmpty)) {
        (true, _) => BullActionStack(
          primary: BullStackAction(label: loc.arkRetry, onPressed: onRetry),
        ),
        (false, true) => BullActionStack(
          primary: BullStackAction(label: loc.arkConfirm, onPressed: onConfirm),
        ),
        _ => null,
      },
    );
  }
}
