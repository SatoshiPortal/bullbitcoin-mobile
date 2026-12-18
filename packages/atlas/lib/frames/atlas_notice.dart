import 'package:material_ui/material_ui.dart';

/// Feedback from the simulator, not a fixture of a wallet screen.
void showAtlasNotice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
