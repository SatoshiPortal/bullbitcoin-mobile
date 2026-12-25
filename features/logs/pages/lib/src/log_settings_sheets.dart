import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/logs_localizations.dart';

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
  final String? dateLabel;
  final VoidCallback onDate;
  final String? clearDateLabel;
  final VoidCallback? onClearDate;
  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onQuery;
  final String? searchHint;

  const LogsFilterContent({
    super.key,
    required this.severities,
    this.dateLabel,
    required this.onDate,
    this.clearDateLabel,
    required this.onClearDate,
    required this.controller,
    required this.query,
    required this.onQuery,
    this.searchHint,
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
          Wrap(
            spacing: 8,
            runSpacing: 0,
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
                  label:
                      dateLabel ??
                      LogsLocalizations.of(context).logsViewerFilterByDate,
                  onPressed: onDate,
                ),
              ),
              if (onClearDate case final clear?) ...[
                const Gap(4),
                IconButton(
                  tooltip:
                      clearDateLabel ??
                      LogsLocalizations.of(context).logsViewerClearFilter,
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
            hint:
                searchHint ??
                LogsLocalizations.of(context).logsViewerSearchHint,
          ),
        ],
      ),
    ),
  );
}

class LogsShareContent extends StatelessWidget {
  final String? shareLabel;
  final String? exportLabel;
  final VoidCallback onShare;
  final VoidCallback onExport;

  const LogsShareContent({
    super.key,
    this.shareLabel,
    this.exportLabel,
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
          title:
              shareLabel ?? LogsLocalizations.of(context).logsShareOptionShare,
          onTap: onShare,
        ),
        BullSettingsEntryItem(
          icon: Icons.file_download_outlined,
          title:
              exportLabel ??
              LogsLocalizations.of(context).logsShareOptionExport,
          onTap: onExport,
        ),
      ],
    ),
  );
}

class LogsDeleteContent extends StatelessWidget {
  final String? title;
  final String? message;
  final String? deleteLabel;
  final String? cancelLabel;
  final VoidCallback onDelete;
  final VoidCallback onCancel;

  const LogsDeleteContent({
    super.key,
    this.title,
    this.message,
    this.deleteLabel,
    this.cancelLabel,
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
            title ?? LogsLocalizations.of(context).logsViewerDeleteTitle,
            style: context.bullType.subtitle
                .copyWith(fontWeight: FontWeight.w500)
                .copyWith(color: context.bull.onSurface),
          ),
          const Gap(16),
          Text(
            message ??
                LogsLocalizations.of(context).logsViewerDeleteConfirmation,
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
                label:
                    deleteLabel ??
                    LogsLocalizations.of(context).logsViewerDeleteButton,
              ),
              BullButton.secondary(
                size: BullButtonSize.small,
                onPressed: onCancel,
                label:
                    cancelLabel ??
                    LogsLocalizations.of(context).logsViewerCancelButton,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

const logsSearchDebounceDuration = Duration(milliseconds: 120);

/// Keeps the query draft and debounce inside the shared filter sheet. The host
/// supplies the search operation and continues to own applied filter state.
class DebouncedLogsFilterContent extends StatefulWidget {
  final List<LogsSeverityChoice> severities;
  final String? dateLabel;
  final VoidCallback onDate;
  final VoidCallback? onClearDate;
  final String initialQuery;
  final ValueChanged<String> onQuery;

  const DebouncedLogsFilterContent({
    super.key,
    required this.severities,
    this.dateLabel,
    required this.onDate,
    this.onClearDate,
    this.initialQuery = '',
    required this.onQuery,
  });

  @override
  State<DebouncedLogsFilterContent> createState() =>
      _DebouncedLogsFilterContentState();
}

class _DebouncedLogsFilterContentState
    extends State<DebouncedLogsFilterContent> {
  late final _query = TextEditingController(text: widget.initialQuery);
  Timer? _pending;

  @override
  void dispose() {
    final pending = _pending;
    final flush = pending?.isActive ?? false;
    pending?.cancel();
    if (flush) widget.onQuery(_query.text);
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LogsFilterContent(
    severities: widget.severities,
    dateLabel: widget.dateLabel,
    onDate: widget.onDate,
    onClearDate: widget.onClearDate,
    controller: _query,
    query: _query.text,
    onQuery: (value) {
      _pending?.cancel();
      _pending = Timer(logsSearchDebounceDuration, () {
        _pending = null;
        widget.onQuery(value);
      });
    },
  );
}
