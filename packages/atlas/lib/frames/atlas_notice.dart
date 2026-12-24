import 'package:material_ui/material_ui.dart';

/// Feedback from the simulator, not a fixture of a wallet screen.
void showAtlasNotice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

void showAtlasExternalLinkNotice(BuildContext context) =>
    showAtlasNotice(context, 'External links are not opened in the atlas.');

void showAtlasTorCheckNotice(BuildContext context) =>
    showAtlasNotice(context, 'Tor connections are not opened in the atlas.');

void showAtlasServerChangeNotice(BuildContext context) =>
    showAtlasNotice(context, 'Server changes are not applied in the atlas.');
