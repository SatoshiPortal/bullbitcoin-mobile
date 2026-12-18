import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings_list_page.dart';

typedef ExportDateFieldData = ({
  String label,
  String? value,
  VoidCallback onTap,
  VoidCallback? onClear,
});

class ExportTransactionsPage extends StatelessWidget {
  const ExportTransactionsPage({
    super.key,
    required this.title,
    required this.description,
    required this.start,
    required this.end,
    required this.anyDateLabel,
    required this.exportLabel,
    required this.onBack,
    required this.onExport,
    required this.loading,
  });

  final String title;
  final String description;
  final ExportDateFieldData start;
  final ExportDateFieldData end;
  final String anyDateLabel;
  final String exportLabel;
  final VoidCallback onBack;
  final VoidCallback onExport;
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
                    BullText(
                      description,
                      style: context.bullType.body.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    const Gap(BullSpacing.lg),
                    BullListGroup(
                      children: [
                        _DateField(data: start, anyDateLabel: anyDateLabel),
                        _DateField(data: end, anyDateLabel: anyDateLabel),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.xs,
                BullSpacing.page,
                BullSpacing.lg,
              ),
              child: BullButton.primary(
                label: exportLabel,
                onPressed: loading ? null : onExport,
                iconData: Icons.file_download,
                iconFirst: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom-sheet content for exporting transaction history as CSV over Activity.
class ExportTransactionsSheet extends StatelessWidget {
  const ExportTransactionsSheet({
    super.key,
    required this.title,
    required this.start,
    required this.end,
    required this.anyDateLabel,
    required this.exportLabel,
    required this.onExport,
    required this.loading,
  });

  final String title;
  final ExportDateFieldData start;
  final ExportDateFieldData end;
  final String anyDateLabel;
  final String exportLabel;
  final VoidCallback onExport;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          BullSpacing.page,
          BullSpacing.xs,
          BullSpacing.page,
          BullSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: .stretch,
          children: [
            Semantics(
              header: true,
              child: BullText(title, style: context.bullType.title),
            ),
            const Gap(BullSpacing.sm),
            BullFadingLinearProgress(
              height: 2,
              trigger: loading,
              backgroundColor: colors.transparent,
              foregroundColor: colors.primary,
            ),
            const Gap(BullSpacing.xs),
            BullListGroup(
              children: [
                _DateField(data: start, anyDateLabel: anyDateLabel),
                _DateField(data: end, anyDateLabel: anyDateLabel),
              ],
            ),
            const Gap(BullSpacing.lg),
            BullButton.primary(
              label: exportLabel,
              onPressed: loading ? null : onExport,
              iconData: Icons.file_download,
              iconFirst: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({required this.data, required this.anyDateLabel});

  final ExportDateFieldData data;
  final String anyDateLabel;

  @override
  Widget build(BuildContext context) {
    final clear = data.onClear;
    return BullListRow(
      icon: Icons.calendar_today_outlined,
      title: data.label,
      value: data.value ?? anyDateLabel,
      onTap: data.onTap,
      showChevron: clear == null,
      trailing: clear == null
          ? null
          : BullInlineIconButton(
              icon: const Icon(Icons.close, size: 18),
              tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
              onPressed: clear,
            ),
    );
  }
}
