import 'package:bull_ui/bull_ui.dart' show PaymentAnimationPalette;
import 'package:material_ui/material_ui.dart';

/// Replaces a finished exchange payment's flow with the order's transaction
/// details once, after the first frame: the details own the payment status
/// behind the app's Status | Details bar, so the flow never stops on a success
/// page of its own, and back from the details leaves to where the flow was
/// opened from. The page shows only the OLED black of the status view until
/// the details cover it; payout-watch updates rebuild it without re-running
/// the handoff.
class ExchangeDoneHandoff extends StatefulWidget {
  const ExchangeDoneHandoff({
    super.key,
    required this.orderId,
    required this.openOrder,
  });

  final String orderId;
  final void Function(BuildContext context, String orderId) openOrder;

  @override
  State<ExchangeDoneHandoff> createState() => _ExchangeDoneHandoffState();
}

class _ExchangeDoneHandoffState extends State<ExchangeDoneHandoff> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.openOrder(context, widget.orderId);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The status view that replaces this page is black in both themes: a
    // themed frame here would flash light before it.
    final palette =
        Theme.of(context).extension<PaymentAnimationPalette>() ??
        PaymentAnimationPalette.standard;
    return Scaffold(backgroundColor: palette.background);
  }
}
