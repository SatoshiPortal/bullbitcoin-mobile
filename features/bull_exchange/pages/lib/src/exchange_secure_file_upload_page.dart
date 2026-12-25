import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../generated/l10n/exchange_localizations.dart';

/// The display states of the document on file.
enum ExchangeUploadStatus { upload, inReview, accepted, rejected, unknown }

/// Document status and upload controls. File selection and submission belong
/// to the caller.
final class ExchangeSecureFileUploadPage extends StatelessWidget {
  final ExchangeUploadStatus? status;
  final bool busy;
  final String? failure;
  final VoidCallback onBack;
  final VoidCallback? onRetry;
  final VoidCallback? onUpload;

  const ExchangeSecureFileUploadPage({
    this.status,
    this.busy = false,
    this.failure,
    this.onRetry,
    this.onUpload,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final colors = context.bull;
    final type = context.bullType;
    final (label, tone) = switch (status) {
      null || ExchangeUploadStatus.upload => (null, BullStatusTone.neutral),
      ExchangeUploadStatus.inReview => (
        loc.exchangeFileUploadStatusInReview,
        BullStatusTone.warning,
      ),
      ExchangeUploadStatus.accepted => (
        loc.exchangeFileUploadStatusAccepted,
        BullStatusTone.success,
      ),
      ExchangeUploadStatus.rejected => (
        loc.exchangeFileUploadStatusRejectedBadge,
        BullStatusTone.error,
      ),
      ExchangeUploadStatus.unknown => (
        loc.exchangeFileUploadStatusUnknown,
        BullStatusTone.neutral,
      ),
    };
    return BullPageShell(
      title: loc.exchangeFileUploadTitle,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: busy),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            child: Text(
              loc.exchangeFileUploadDocumentTitle,
              style: type.pageTitle.copyWith(color: colors.text),
            ),
          ),
          const Gap(BullSpacing.sm),
          Text(
            loc.exchangeFileUploadInstructions,
            style: type.body.copyWith(color: colors.textMuted),
          ),
          const Gap(BullSpacing.lg),
          if (label != null)
            BullListGroup(
              children: [
                BullListRow(
                  icon: Icons.description_outlined,
                  title: loc.exchangeFileUploadTitle,
                  trailing: MergeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BullStatusDot(tone: tone),
                        const Gap(BullSpacing.xs),
                        Text(
                          label,
                          style: type.caption.copyWith(
                            color: tone.textColor(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (failure case final problem?) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                problem,
                textAlign: TextAlign.center,
                style: type.body.copyWith(color: colors.error),
              ),
            ),
            const Gap(BullSpacing.sm),
          ],
          if (onRetry case final retry?)
            BullButton.secondary(label: loc.retry, onPressed: retry)
          else if (status == ExchangeUploadStatus.upload ||
              status == ExchangeUploadStatus.rejected)
            BullButton.primary(
              label: status == ExchangeUploadStatus.rejected
                  ? loc.exchangeFileUploadTapToReupload
                  : loc.exchangeFileUploadButton,
              iconData: Icons.upload_file,
              uppercase: true,
              onPressed: onUpload,
            ),
        ],
      ),
    );
  }
}
