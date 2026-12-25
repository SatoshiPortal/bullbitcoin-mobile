import 'package:material_ui/material_ui.dart' show BuildContext, VoidCallback;
import 'package:transactions_pages/transactions_pages.dart'
    show shareTransactionIdentifier;

VoidCallback atlasIdentifierShare(BuildContext context, String value) =>
    () => shareTransactionIdentifier(context, value);

/// Keeps the explorer button visible without navigating away from the atlas.
void atlasIdentifierExplorer() {}
