import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings_list_page.dart';

class LabelsPage extends StatelessWidget {
  const LabelsPage({
    super.key,
    required this.title,
    this.heading,
    required this.description,
    required this.importLabel,
    required this.exportLabel,
    required this.onBack,
    this.importSubtitle,
    this.exportSubtitle,
    this.onImport,
    this.onExport,
    this.loading = false,
  });

  final String title;
  final String? heading;
  final String description;
  final String importLabel;
  final String exportLabel;
  final String? importSubtitle;
  final String? exportSubtitle;
  final VoidCallback onBack;
  final VoidCallback? onImport;
  final VoidCallback? onExport;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullScaffold(
      appBar: SettingsPageBar(title: title, onBack: onBack),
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
                    if (heading case final text? when text.isNotEmpty) ...[
                      Semantics(
                        header: true,
                        child: BullText(
                          text,
                          style: context.bullType.subtitle.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Gap(BullSpacing.sm),
                    ],
                    BullText(
                      description,
                      style: context.bullType.body.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    const Gap(BullSpacing.lg),
                    BullListGroup(
                      children: [
                        SettingsListRow(
                          icon: Icons.file_upload_outlined,
                          title: importLabel,
                          subtitle: importSubtitle,
                          onTap: loading ? null : onImport,
                        ),
                        SettingsListRow(
                          icon: Icons.file_download_outlined,
                          title: exportLabel,
                          subtitle: exportSubtitle,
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
