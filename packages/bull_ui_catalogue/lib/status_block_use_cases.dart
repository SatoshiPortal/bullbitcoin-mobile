import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

Widget connectionStatus(BuildContext context) => Padding(
  padding: const EdgeInsets.all(BullSpacing.page),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullStatusBlock(
        icon: Icons.info_outline,
        tone: BullStatusTone.neutral,
        title: 'Not connected',
        action: BullButton.secondary(
          label: 'Connect',
          uppercase: true,
          onPressed: () {},
        ),
      ),
      const Gap(BullSpacing.lg),
      const BullStatusBlock(
        icon: Icons.hourglass_empty,
        tone: BullStatusTone.warning,
        title: 'Connecting · 42%',
        description: 'Trying the direct connection.',
        progress: LinearProgressIndicator(value: .42),
      ),
      const Gap(BullSpacing.lg),
      const BullStatusBlock(
        icon: Icons.check_circle_outline,
        tone: BullStatusTone.success,
        title: 'Connected',
        description: 'The service is ready.',
      ),
      const Gap(BullSpacing.lg),
      BullStatusBlock(
        icon: Icons.error_outline,
        tone: BullStatusTone.error,
        title: 'Connection failed',
        description: 'Check your network and try again.',
        action: BullButton.secondary(
          label: 'Retry',
          uppercase: true,
          onPressed: () {},
        ),
      ),
    ],
  ),
);
