import 'package:material_ui/material_ui.dart';

/// Feedback from the simulator, not a fixture of a wallet screen.
void showAtlasNotice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// The atlas does not persist what a server sheet changes.
void showAtlasServerChangeNotice(BuildContext context) =>
    showAtlasNotice(context, 'Server changes are not applied in the atlas.');
