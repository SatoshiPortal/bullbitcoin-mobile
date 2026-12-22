import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

void showSettingsFeedback(BuildContext context, {required String message}) =>
    BullSnackBar.show(context, message: message);

void showShortcutsRestored(
  OverlayState overlay, {
  required String message,
  required String undoLabel,
  required VoidCallback onUndo,
}) => BullSnackBar.showOnOverlay(
  overlay,
  message: message,
  actionLabel: undoLabel,
  onAction: onUndo,
);

Future<bool> confirmSettingsChange(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required String cancelLabel,
}) => BullConfirmDialog.show(
  context,
  title: title,
  message: message,
  confirmLabel: confirmLabel,
  cancelLabel: cancelLabel,
);

Future<bool> confirmSettingsChangeInSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required String cancelLabel,
}) async =>
    await BullBottomSheet.show<bool>(
      context: context,
      child: Builder(
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(BullSpacing.page),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  namesRoute: true,
                  child: BullSectionHeader(title: title),
                ),
                BullText(message),
                const Gap(BullSpacing.lg),
                BullButton.primary(
                  label: confirmLabel,
                  onPressed: () => Navigator.pop(context, true),
                ),
                const Gap(BullSpacing.xs),
                BullButton.secondary(
                  label: cancelLabel,
                  onPressed: () => Navigator.pop(context, false),
                ),
              ],
            ),
          ),
        ),
      ),
    ) ??
    false;

Future<void> showRestartRequiredDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String closeLabel,
  required VoidCallback onClose,
}) => BullDialog.show<void>(
  context: context,
  isDismissible: false,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: PopScope(canPop: false, child: Text(message)),
    actions: [
      BullButton.primary(
        label: closeLabel,
        onPressed: onClose,
        size: BullButtonSize.small,
        compact: true,
      ),
    ],
  ),
);

Future<bool?> showErrorReportingConsent(
  BuildContext context, {
  required String title,
  required List<({String text, bool emphasized})> paragraphs,
  required String cancelLabel,
  required String acceptLabel,
}) => BullBottomSheet.show<bool>(
  context: context,
  child: _ErrorReportingConsent(
    title: title,
    paragraphs: paragraphs,
    cancelLabel: cancelLabel,
    acceptLabel: acceptLabel,
  ),
);

class _ErrorReportingConsent extends StatelessWidget {
  final String title;
  final List<({String text, bool emphasized})> paragraphs;
  final String cancelLabel;
  final String acceptLabel;

  const _ErrorReportingConsent({
    required this.title,
    required this.paragraphs,
    required this.cancelLabel,
    required this.acceptLabel,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 24),
            Icon(Icons.bug_report, size: 48, color: context.bull.primary),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: BullText(
                title,
                style: context.bullType.subtitle.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 16),
            for (final (index, paragraph) in paragraphs.indexed) ...[
              if (index > 0) const SizedBox(height: 8),
              Text(
                paragraph.text,
                style: context.bullType.body.copyWith(
                  color: context.bull.secondary.withValues(alpha: 0.7),
                  fontWeight: paragraph.emphasized ? FontWeight.bold : null,
                ),
                textAlign: TextAlign.justify,
              ),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: BullButton.secondary(
                    label: cancelLabel,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: BullButton.primary(
                    label: acceptLabel,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// The confirmation before an Electrum custom server is deleted; the last
/// custom server also carries the privacy notice.
Future<bool> confirmElectrumServerDeletion(
  BuildContext context, {
  required String url,
  required bool isLast,
}) {
  final copy = BullUiLocalizations.of(context);
  return confirmSettingsChange(
    context,
    title: copy.electrumDeleteServerTitle,
    message: [
      if (isLast) copy.electrumDeletePrivacyNotice,
      copy.electrumDeleteConfirmation(url),
    ].join('\n\n'),
    confirmLabel: copy.electrumDelete,
    cancelLabel: copy.electrumCancel,
  );
}

/// The confirmation before the Mempool custom server is deleted.
Future<bool> confirmMempoolServerDeletion(BuildContext context) {
  final copy = BullUiLocalizations.of(context);
  return confirmSettingsChange(
    context,
    title: copy.mempoolCustomServerDeleteTitle,
    message: copy.mempoolCustomServerDeleteMessage,
    confirmLabel: copy.mempoolServerDelete,
    cancelLabel: copy.mempoolServerCancel,
  );
}
