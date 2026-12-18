import 'package:bull_ui/bull_ui.dart';

/// Scanning button and its inline progress/result on the wallet details page.
class WalletDiscoveryControl extends StatelessWidget {
  const WalletDiscoveryControl({
    super.key,
    required this.label,
    required this.running,
    required this.message,
    required this.onScan,
  });

  final String label;
  final bool running;
  final String? message;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      BullButton.primary(label: label, onPressed: running ? null : onScan),
      BullFadingLinearProgress(trigger: running),
      if (message case final status?)
        BullText(status, style: context.bullType.body),
    ],
  );
}
