import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:material_ui/material_ui.dart' show BuildContext;

/// Viewer feedback when a phone frame cannot follow an app navigation site.
void showAtlasNavigationUnavailable(BuildContext context) =>
    BullSnackBar.show(context, message: 'Not available in this preview');
