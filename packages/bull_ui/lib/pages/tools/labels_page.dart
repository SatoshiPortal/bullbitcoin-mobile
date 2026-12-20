import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings_list_page.dart';

class LabelsPage extends StatelessWidget {
  const LabelsPage({
    super.key,
    required this.onBack,
    required this.onImport,
    required this.onExport,
    required this.loading,
  });

  final VoidCallback onBack;
  final VoidCallback? onImport;
  final VoidCallback? onExport;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = BullUiLocalizations.of(context);
    return BullScaffold(
      appBar: SettingsPageBar(title: loc.bip329LabelsTitle, onBack: onBack),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            BullFadingLinearProgress(
              height: 3,
              trigger: loading,
              backgroundColor: colors.transparent,
              foregroundColor: colors.primary,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.page,
                  vertical: BullSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    BullText(
                      loc.bip329LabelsDescription,
                      style: context.bullType.body.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    const Gap(BullSpacing.lg),
                    BullListGroup(
                      children: [
                        SettingsListRow(
                          icon: Icons.file_upload_outlined,
                          title: loc.bip329LabelsImportButton,
                          subtitle: loc.bip329LabelsImportSubtitle,
                          onTap: loading ? null : onImport,
                        ),
                        SettingsListRow(
                          icon: Icons.file_download_outlined,
                          title: loc.bip329LabelsExportButton,
                          subtitle: loc.bip329LabelsExportSubtitle,
                          onTap: loading ? null : onExport,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
