import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The PIN management page, with actions resolved by the caller.
class PinSettingsView extends StatelessWidget {
  final String title;
  final String heading;
  final String description;
  final String editLabel;
  final String removeLabel;
  final String backupLabel;
  final String? backupWarning;
  final VoidCallback onBack;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;
  final VoidCallback onBackUp;

  const PinSettingsView({
    super.key,
    required this.title,
    required this.heading,
    required this.description,
    required this.editLabel,
    required this.removeLabel,
    required this.backupLabel,
    this.backupWarning,
    required this.onBack,
    required this.onEdit,
    required this.onRemove,
    required this.onBackUp,
  });

  @override
  Widget build(BuildContext context) {
    final warning = backupWarning;
    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(onBack: onBack, title: title),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 32,
                  vertical: 24,
                ),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        heading,
                        style: context.bullType.subtitle
                            .copyWith(fontWeight: FontWeight.w500)
                            .copyWith(color: context.bull.onSurface),
                      ),
                    ),
                    const Gap(16),
                    Text(
                      description,
                      style: context.bullType.body.copyWith(
                        color: context.bull.textMuted,
                      ),
                    ),
                    if (warning != null) ...[
                      const Gap(24),
                      BullInfoCard(
                        description: warning,
                        tagColor: context.bull.warning,
                        bgColor: context.bull.warningContainer,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  if (warning != null) ...[
                    BullButton.secondary(
                      label: backupLabel,
                      onPressed: onBackUp,
                    ),
                    const Gap(16),
                  ],
                  BullButton.secondary(label: editLabel, onPressed: onEdit),
                  const Gap(16),
                  if (onRemove != null)
                    BullButton.primary(label: removeLabel, onPressed: onRemove),
                  const Gap(24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
