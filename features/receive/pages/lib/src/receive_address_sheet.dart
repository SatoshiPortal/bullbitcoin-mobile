import '../generated/l10n/receive_localizations.dart' show ReceiveLocalizations;

import 'package:material_ui/material_ui.dart' show Builder, WidgetBuilder;
import 'package:bull_ui/bull_ui.dart';

/// The receive address opened from its card, as transaction details open an
/// address: the full value, Copy address, explorer and share. It shows and
/// copies the whole request, so a Payjoin URI or an amount travel with the
/// address and the sender's amount is locked.
final class ReceiveAddressSheet extends StatelessWidget {
  final String address;

  /// What the QR holds, shown and copied in place of the bare address.
  final String request;
  final VoidCallback onShare;
  final VoidCallback? onExplorer;

  const ReceiveAddressSheet({
    super.key,
    required this.address,
    required this.request,
    required this.onShare,
    this.onExplorer,
  });

  static Future<void> show(
    BuildContext context, {
    required WidgetBuilder builder,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: Builder(builder: builder),
  );

  @override
  Widget build(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    return BullValueSheet(
      title: loc.receiveAddress,
      value: request.isEmpty ? address : request,
      copyLabel: loc.receiveCopyAddress,
      copiedMessage: loc.copiedToClipboard,
      actions: [
        if (onExplorer case final action?)
          BullValueAction(label: loc.detailsViewInExplorer, onPressed: action),
        BullValueAction(label: loc.detailsShare, onPressed: onShare),
      ],
    );
  }
}
