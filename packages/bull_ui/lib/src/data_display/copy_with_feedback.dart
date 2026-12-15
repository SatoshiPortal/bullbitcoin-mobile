import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/bull_snack_bar.dart';

Future<void> copyWithFeedback(
  BuildContext context,
  String value,
  String copiedMessage,
) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  await Clipboard.setData(ClipboardData(text: value));
  BullSnackBar.showOnOverlay(overlay, message: copiedMessage);
}
