import 'package:flutter/widgets.dart';

/// Opens the order's transaction details once, after the first frame, so a
/// finished exchange payment lands on the app's Status | Details bar instead
/// of stopping on a success page of its own. Payout-watch updates rebuild the
/// page without re-running this.
class ExchangeDoneHandoff extends StatefulWidget {
  const ExchangeDoneHandoff({
    super.key,
    required this.orderId,
    required this.openOrder,
    required this.child,
  });

  final String orderId;
  final void Function(BuildContext context, String orderId) openOrder;
  final Widget child;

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
  Widget build(BuildContext context) => widget.child;
}
