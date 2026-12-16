import '../../exchange_l10n.dart';

import 'package:bull_ui/bull_ui.dart' show BullBottomSheet;
import 'package:bull_ui/pages.dart' show ExchangeSignInRequiredSheet;
import 'package:material_ui/material_ui.dart';

abstract final class NotLoggedInBottomSheet {
  static Future<void> show(
    BuildContext context, {
    required String message,
    required VoidCallback onSignIn,
  }) => BullBottomSheet.show(
    context: context,
    child: Builder(
      builder: (sheetContext) => ExchangeSignInRequiredSheet(
        title: sheetContext.loc.notLoggedInTitle,
        message: message,
        signInLabel: sheetContext.loc.loginButton,
        onSignIn: () {
          Navigator.of(sheetContext).pop();
          onSignIn();
        },
      ),
    ),
  );
}
