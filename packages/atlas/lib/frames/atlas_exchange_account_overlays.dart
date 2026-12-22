import 'package:bull_ui/bull_ui.dart' show BullDialog;
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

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
