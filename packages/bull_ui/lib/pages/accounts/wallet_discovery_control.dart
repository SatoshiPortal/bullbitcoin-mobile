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
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullButton.secondary(
        label: label,
        uppercase: true,
        onPressed: running ? null : onScan,
      ),
      const Gap(BullSpacing.xs),
      BullFadingLinearProgress(
        trigger: running,
        backgroundColor: context.bull.surface,
        foregroundColor: context.bull.primary,
      ),
      if (message case final status?) ...[
        const Gap(BullSpacing.xs),
        BullText(
          status,
          style: context.bullType.caption.copyWith(
            color: context.bull.textMuted,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    ],
  );
}
