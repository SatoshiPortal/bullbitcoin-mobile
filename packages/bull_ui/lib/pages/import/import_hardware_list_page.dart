import 'package:bull_ui/bull_ui.dart';

typedef ImportHardwareDeviceData = ({String title, VoidCallback onTap});

/// The hardware wallet list (`i-hw`): one sentence on what importing a
/// hardware wallet means, then a row per supported device.
class ImportHardwareListPage extends StatelessWidget {
  final String title;
  final String description;
  final List<ImportHardwareDeviceData> devices;
  final VoidCallback onBack;

  const ImportHardwareListPage({
    super.key,
    required this.title,
    required this.description,
    required this.devices,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          description,
          style: context.bullType.body.copyWith(color: context.bull.textMuted),
        ),
        const Gap(BullSpacing.md),
        BullListGroup(
          children: [
            for (final device in devices)
              BullListRow(
                density: BullListRowDensity.compact,
                title: device.title,
                onTap: device.onTap,
              ),
          ],
        ),
      ],
    ),
  );
}
