import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';

void _showFailure(BuildContext context) {
  if (context.mounted) {
    BullSnackBar.show(context, message: 'Oops! Something went wrong');
  }
}

VoidCallback atlasIdentifierShare(BuildContext context, String value) =>
    () async {
      if (await BullIdentifierShare.share(context, value) case Err()) {
        _showFailure(context);
      }
    };

/// Keeps the explorer button visible without navigating away from the atlas.
void atlasIdentifierExplorer() {}
