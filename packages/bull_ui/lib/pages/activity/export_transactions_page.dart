import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullFadingLinearProgress,
        BullText,
        BullThemeX,
        BullTopBar,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';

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
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  const Gap(20),
                  BullText(
                    description,
                    style: context.bullType.body.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const Gap(32),
                  _DateField(data: start, anyDateLabel: anyDateLabel),
                  const Gap(12),
                  _DateField(data: end, anyDateLabel: anyDateLabel),
                  const Gap(32),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 20),
            child: BullButton.secondary(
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

class _DateField extends StatelessWidget {
  const _DateField({required this.data, required this.anyDateLabel});

  final ExportDateFieldData data;
  final String anyDateLabel;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: data.onTap,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: data.label,
        border: const OutlineInputBorder(),
        suffixIcon: data.onClear == null
            ? const Icon(Icons.calendar_today)
            : IconButton(
                icon: const Icon(Icons.clear),
                tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
                onPressed: data.onClear,
              ),
      ),
      child: BullText(
        data.value ?? anyDateLabel,
        style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
      ),
    ),
  );
}
