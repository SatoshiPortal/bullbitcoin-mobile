import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The PIN management page, with actions resolved by the caller.
class PinSettingsPage extends StatelessWidget {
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

  const PinSettingsPage({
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
    final colors = context.bull;
    final type = context.bullType;
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(onBack: onBack, title: title),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.page,
                  vertical: BullSpacing.md,
                ),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      heading,
                      style: type.pageTitle.copyWith(color: colors.onSurface),
                    ),
                  ),
                  const Gap(BullSpacing.xs),
                  Text(
                    description,
                    style: type.body.copyWith(color: colors.textMuted),
                  ),
                  if (warning != null) ...[
                    const Gap(BullSpacing.lg),
                    BullNotice(body: warning, tone: BullNoticeTone.warning),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.sm,
                BullSpacing.page,
                BullSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (warning != null) ...[
                    BullButton.primary(
                      label: backupLabel,
                      uppercase: true,
                      onPressed: onBackUp,
                    ),
                    const Gap(BullSpacing.sm),
                  ],
                  BullButton.secondary(
                    label: editLabel,
                    uppercase: true,
                    onPressed: onEdit,
                  ),
                  if (onRemove != null) ...[
                    const Gap(BullSpacing.sm),
                    BullButton.primary(
                      label: removeLabel,
                      uppercase: true,
                      onPressed: onRemove,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
