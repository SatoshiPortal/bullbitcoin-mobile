import 'package:atlas/viewer/atlas_fixture_lifecycle.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAccountDeletionSheet,
        ExchangeAuthLoginFailureDialog,
        ExchangeDeletionRequestedSheet;
import 'package:material_ui/material_ui.dart';

/// Runs fixture-only overlay effects without a session or account.
abstract final class AtlasExchangeAccountOverlays {
  static Future<void> requestDeletion(BuildContext context) =>
      ExchangeAccountDeletionSheet.show(
        context,
        onConfirm: () async {
          if (context.mounted) {
            await ExchangeDeletionRequestedSheet.show(context);
          }
        },
      );
}

/// Opens the synthetic login failure once when the viewer selects its fixture.
Widget atlasExchangeLoginFailure({
  required Widget child,
  required ValueChanged<bool> onDismissed,
}) => AtlasFixtureMountEffect(
  onMount: (context) async {
    final retry = await ExchangeAuthLoginFailureDialog.show(
      context,
      useRootNavigator: false,
    );
    if (context.mounted) onDismissed(retry ?? false);
  },
  child: child,
);
