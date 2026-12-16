import 'package:bull_ui/bull_ui.dart'
    show BullBottomSheet, BullDialog, BullSnackBar;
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

  static Future<void> showDeletionRequested(BuildContext context) =>
      BullBottomSheet.show<void>(
        context: context,
        isDismissible: false,
        child: Builder(
          builder: (sheetContext) => ExchangeDeletionRequestedSheet(
            title: 'Account Deletion Requested',
            description: 'Your account deletion request has been made. It will be processed within 5 working days.',
            closeLabel: 'Close',
            onClose: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      );
}

/// Opens the synthetic login failure once when the viewer selects its fixture.
final class AtlasExchangeLoginFailure extends StatefulWidget {
  final Widget child;
  final ValueChanged<bool> onDismissed;

  const AtlasExchangeLoginFailure({
    required this.child,
    required this.onDismissed,
    super.key,
  });

  @override
  State<AtlasExchangeLoginFailure> createState() =>
      _AtlasExchangeLoginFailureState();
}

class _AtlasExchangeLoginFailureState extends State<AtlasExchangeLoginFailure> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final retry = await BullDialog.show<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) => ExchangeAuthLoginFailureDialog.build(
          dialogContext,
          title: 'Login Failed',
          message: 'An error occurred, please try logging in again.',
          acknowledgeLabel: 'OK',
          retryLabel: 'Retry',
          onAcknowledge: () => Navigator.of(dialogContext).pop(false),
          onRetry: () => Navigator.of(dialogContext).pop(true),
        ),
      );
      if (mounted) widget.onDismissed(retry ?? false);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
