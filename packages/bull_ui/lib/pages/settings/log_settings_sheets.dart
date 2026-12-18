import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef LogsSeverityChoice = ({
  String id,
  String label,
  bool selected,
  Color color,
  VoidCallback onToggle,
});

Future<void> showLogsSettingsSheet(BuildContext context, Widget content) =>
    BullBottomSheet.show<void>(context: context, child: content);

class LogsFilterContent extends StatelessWidget {
  final List<LogsSeverityChoice> severities;
  final String dateLabel;
  final VoidCallback onDate;
  final String clearDateLabel;
  final VoidCallback? onClearDate;
  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onQuery;
  final String searchHint;

  const LogsFilterContent({
    super.key,
    required this.severities,
    required this.dateLabel,
    required this.onDate,
    required this.clearDateLabel,
    required this.onClearDate,
    required this.controller,
    required this.query,
    required this.onQuery,
    required this.searchHint,
  });

  @override
  Widget build(BuildContext context) => AnimatedPadding(
    duration: const Duration(milliseconds: 150),
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: context.bull.textMuted,
                borderRadius: BorderRadius.circular(context.bullShapes.dot),
              ),
            ),
          ),
          const Gap(16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final severity in severities)
                BullFilterChip.selectable(
                  key: ValueKey('log-severity-${severity.id}'),
                  label: severity.label,
                  selected: severity.selected,
                  selectionColor: severity.color,
                  onSelected: (_) => severity.onToggle(),
                ),
            ],
          ),
          const Gap(12),
          Row(
            children: [
              Expanded(
                child: BullButton.secondary(
                  size: BullButtonSize.small,
                  width: double.infinity,
                  label: dateLabel,
                  onPressed: onDate,
                ),
              ),
              if (onClearDate case final clear?) ...[
                const Gap(4),
                IconButton(
                  tooltip: clearDateLabel,
                  onPressed: clear,
                  icon: Icon(Icons.clear, color: context.bull.primary),
                ),
              ],
            ],
          ),
          const Gap(12),
          BullInputText(
            uiKey: const ValueKey('logs-search'),
            controller: controller,
            value: query,
            onChanged: onQuery,
            hint: searchHint,
          ),
        ],
      ),
    ),
  );
}

class LogsShareContent extends StatelessWidget {
  final String shareLabel;
  final String exportLabel;
  final VoidCallback onShare;
  final VoidCallback onExport;

  const LogsShareContent({
    super.key,
    required this.shareLabel,
    required this.exportLabel,
    required this.onShare,
    required this.onExport,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullSettingsEntryItem(
          icon: Icons.share_sharp,
          title: shareLabel,
          onTap: onShare,
        ),
        BullSettingsEntryItem(
          icon: Icons.file_download_outlined,
          title: exportLabel,
          onTap: onExport,
        ),
      ],
    ),
  );
}

class LogsDeleteContent extends StatelessWidget {
  final String title;
  final String message;
  final String deleteLabel;
  final String cancelLabel;
  final VoidCallback onDelete;
  final VoidCallback onCancel;

  const LogsDeleteContent({
    super.key,
    required this.title,
    required this.message,
    required this.deleteLabel,
    required this.cancelLabel,
    required this.onDelete,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.of(context).size.height * 0.3,
    ),
    color: context.bull.background,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          const Gap(16),
          Text(
            title,
            style: context.bullType.subtitle
                .copyWith(fontWeight: FontWeight.w500)
                .copyWith(color: context.bull.onSurface),
          ),
          const Gap(16),
          Text(
            message,
            style: context.bullType.body.copyWith(
              color: context.bull.onSurface,
            ),
          ),
          const Gap(16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              BullButton.primary(
                size: BullButtonSize.small,
                onPressed: onDelete,
                label: deleteLabel,
              ),
              BullButton.secondary(
                size: BullButtonSize.small,
                onPressed: onCancel,
                label: cancelLabel,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

const logsSearchDebounceDuration = Duration(milliseconds: 120);
