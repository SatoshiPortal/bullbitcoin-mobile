import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/network_localizations.dart';

/// The confirmation before an Electrum custom server is deleted; the last
/// custom server also carries the privacy notice.
Future<bool> confirmElectrumServerDeletion(
  BuildContext context, {
  required String url,
  required bool isLast,
}) {
  final copy = NetworkLocalizations.of(context);
  return BullConfirmDialog.show(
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
  final copy = NetworkLocalizations.of(context);
  return BullConfirmDialog.show(
    context,
    title: copy.mempoolCustomServerDeleteTitle,
    message: copy.mempoolCustomServerDeleteMessage,
    confirmLabel: copy.mempoolServerDelete,
    cancelLabel: copy.mempoolServerCancel,
  );
}
