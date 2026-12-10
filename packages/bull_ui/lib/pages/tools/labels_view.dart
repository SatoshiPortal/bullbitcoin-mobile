import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class LabelsView extends StatelessWidget {
  const LabelsView({
    super.key,
    required this.title,
    required this.heading,
    required this.description,
    required this.importLabel,
    required this.exportLabel,
    required this.onBack,
    this.onImport,
    this.onExport,
    this.loading = false,
  });

  final String title;
  final String heading;
  final String description;
  final String importLabel;
  final String exportLabel;
  final VoidCallback onBack;
  final VoidCallback? onImport;
  final VoidCallback? onExport;
  final bool loading;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(onBack: onBack, title: title),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          height: 3,
          trigger: loading,
          backgroundColor: context.bull.onPrimary,
          foregroundColor: context.bull.primary,
        ),
      ),
    ),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            const Gap(20),
            Semantics(
              header: true,
              child: BullText(
                heading,
                style: context.bullType.subtitle.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                textAlign: .center,
              ),
            ),
            const Gap(16),
            BullText(
              description,
              style: context.bullType.body.copyWith(
                fontWeight: FontWeight.w500,
              ),
              textAlign: .center,
            ),
            const Spacer(),
            BullButton.secondary(
              label: importLabel,
              onPressed: loading ? null : onImport,
              iconData: Icons.file_upload,
              iconFirst: true,
            ),
            const Gap(12),
            BullButton.secondary(
              label: exportLabel,
              onPressed: loading ? null : onExport,
              iconData: Icons.file_download,
              iconFirst: true,
            ),
            const Gap(20),
          ],
        ),
      ),
    ),
  );
}
