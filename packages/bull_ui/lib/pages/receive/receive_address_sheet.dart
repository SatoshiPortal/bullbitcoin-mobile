import 'package:material_ui/material_ui.dart' show Builder, WidgetBuilder;
import 'package:bull_ui/bull_ui.dart';

/// The receive address opened from its card, as transaction details open an
/// address: the full value, Copy address, explorer and share. It shows and
/// copies the whole request, so a Payjoin URI, an amount or a note travel
/// with the address and the sender's amount is locked.
final class ReceiveAddressSheet extends StatelessWidget {
  final String title;
  final String address;
  final String copyLabel;
  final String copiedMessage;

  /// What the QR holds, shown and copied in place of the bare address.
  final String request;
  final String shareLabel;
  final VoidCallback onShare;
  final String? explorerLabel;
  final VoidCallback? onExplorer;

  const ReceiveAddressSheet({
    super.key,
    required this.title,
    required this.address,
    required this.copyLabel,
    required this.copiedMessage,
    required this.request,
    required this.shareLabel,
    required this.onShare,
    this.explorerLabel,
    this.onExplorer,
  }) : assert((explorerLabel == null) == (onExplorer == null));

  static Future<void> show(
    BuildContext context, {
    required WidgetBuilder builder,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: Builder(builder: builder),
  );

  @override
  Widget build(BuildContext context) {
    return BullIdentifierSheet(
      title: title,
      value: request.isEmpty ? address : request,
      copyLabel: copyLabel,
      copiedMessage: copiedMessage,
      shareLabel: shareLabel,
      onShare: onShare,
      explorerLabel: explorerLabel,
      onExplorer: onExplorer,
      closeOnCopy: true,
    );
  }
}
