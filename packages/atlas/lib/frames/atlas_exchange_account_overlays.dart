import 'package:bull_ui/bull_ui.dart' show BullBottomSheet, BullSnackBar;
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

/// Runs fixture-only overlay effects without a session or account.
abstract final class AtlasExchangeAccountOverlays {
  static Future<bool> confirm(
    BuildContext context,
    ExchangeAccountConfirmationData data,
  ) async {
    final result = await BullBottomSheet.show<bool>(
      context: context,
      child: Builder(
        builder: (sheetContext) => ExchangeAccountConfirmationSheet(
          data: data,
          onCancel: () => Navigator.of(sheetContext).pop(false),
          onConfirm: () => Navigator.of(sheetContext).pop(true),
        ),
      ),
    );
    return result ?? false;
  }

  static void showIncompleteSignOut(
    BuildContext context, {
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
  }) => BullSnackBar.showOnOverlay(
    Overlay.of(context),
    message: message,
    actionLabel: actionLabel,
    onAction: onAction,
  );

  static Future<void> requireSignIn(
    BuildContext context, {
    required String title,
    required String message,
    required String signInLabel,
    required VoidCallback onSignIn,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: Builder(
      builder: (sheetContext) => ExchangeSignInRequiredSheet(
        title: title,
        message: message,
        signInLabel: signInLabel,
        onSignIn: () {
          Navigator.of(sheetContext).pop();
          onSignIn();
        },
      ),
    ),
  );
}
