import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/access_localizations.dart';

/// The PIN management page, with actions resolved by the caller.
class PinSettingsPage extends StatelessWidget {
  final String? backupWarning;
  final bool backupRequired;
  final bool isPinSet;
  final VoidCallback onBack;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;
  final VoidCallback onBackUp;

  const PinSettingsPage({
    super.key,
    this.backupWarning,
    this.backupRequired = false,
    required this.isPinSet,
    required this.onBack,
    required this.onEdit,
    required this.onRemove,
    required this.onBackUp,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AccessLocalizations.of(context);
    final editLabel = isPinSet
        ? loc.pinCodeChangeButton
        : loc.pinCodeCreateButton;
    final warning =
        backupWarning ??
        (backupRequired ? loc.pinCodeBackupRequiredWarning : null);
    final colors = context.bull;
    final type = context.bullType;
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          onBack: onBack,
          title: loc.pinCodeSecurityPinTitle,
        ),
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
                      loc.pinCodeManageTitle,
                      style: type.pageTitle.copyWith(color: colors.onSurface),
                    ),
                  ),
                  const Gap(BullSpacing.xs),
                  Text(
                    loc.pinCodeCreateDescription,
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
                      label: loc.backupSettingsStartBackup,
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
                      label: loc.pinCodeRemoveButton,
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
