import 'package:bull_ui/bull_ui.dart';

import 'dart:async';

import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:logs_pages/logs_pages.dart'
    show
        LogSettingsPage,
        LogsDeleteContent,
        LogsFilterButton,
        LogsFilterContent,
        LogsList,
        LogsLoadProgress,
        LogsShareContent,
        logsSearchDebounceDuration,
        showLogsSettingsSheet;
import 'package:settings_pages/settings_pages.dart' show showSettingsFeedback;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart'
    show DateTimeRange, StateSetter, StatefulBuilder, showDateRangePicker;

class SettingsLogsFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsLogsFrame({required this.entry, super.key});

  @override
  State<SettingsLogsFrame> createState() => _SettingsLogsFrameState();
}

class _SettingsLogsFrameState extends State<SettingsLogsFrame> {
  bool wrap = false;
  final query = TextEditingController();
  var _appliedQuery = '';
  Timer? _queryTimer;
  final severities = <String>{};
  DateTimeRange? dates;
  var rows = <(String, String, String)>[
    ('2026-12-09T09:44:18Z', 'CONFIG', 'Preferences loaded'),
    ('2026-12-09T09:43:02Z', 'WARNING', 'Tor connection unavailable'),
    ('2026-12-09T09:42:14Z', 'FINE', 'Wallet sync completed'),
  ];

  @override
  void dispose() {
    _queryTimer?.cancel();
    query.dispose();
    super.dispose();
  }

  Color _color(BuildContext context, String level) => switch (level) {
    'WARNING' => context.bull.warning,
    'FINE' => context.bull.success,
    _ => context.bull.textMuted,
  };

  bool _inDates(String time) {
    final range = dates;
    if (range == null) return true;
    final stamp = DateTime.parse(time).toLocal();
    final day = DateTime(stamp.year, stamp.month, stamp.day);
    return !day.isBefore(range.start) && !day.isAfter(range.end);
  }

  String _formatDate(DateTime date) => '${date.day}/${date.month}/${date.year}';

  String _display(String time, String level, String message) =>
      '$time | $level | $message';

  Future<void> _filter(BuildContext context, StateSetter updatePage) async {
    await showLogsSettingsSheet(
      context,
      StatefulBuilder(
        builder: (context, updateFilter) {
          final range = dates;
          void update(VoidCallback change) {
            updatePage(change);
            updateFilter(() {});
          }

          return LogsFilterContent(
            severities: [
              for (final level in const ['FINE', 'CONFIG', 'WARNING'])
                if (rows.any((row) => row.$2 == level))
                  (
                    id: level.toLowerCase(),
                    label: level,
                    selected: severities.contains(level),
                    color: _color(context, level),
                    onToggle: () => update(() {
                      if (!severities.remove(level)) severities.add(level);
                    }),
                  ),
            ],
            dateLabel: range == null
                ? 'Filter by Date'
                : '${_formatDate(range.start)} - ${_formatDate(range.end)}',
            onDate: () async {
              final result = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
                initialDateRange: range,
              );
              if (context.mounted && result != null) {
                update(() => dates = result);
              }
            },
            clearDateLabel: 'Clear filter',
            onClearDate: range == null
                ? null
                : () => update(() => dates = null),
            controller: query,
            query: query.text,
            onQuery: (value) {
              _queryTimer?.cancel();
              _queryTimer = Timer(logsSearchDebounceDuration, () {
                if (context.mounted) updatePage(() => _appliedQuery = value);
              });
              updateFilter(() {});
            },
            searchHint: 'Search logs',
          );
        },
      ),
    );
    _queryTimer?.cancel();
    if (context.mounted) updatePage(() => _appliedQuery = query.text);
  }

  Future<void> _delete(BuildContext context, StateSetter updatePage) =>
      showLogsSettingsSheet(
        context,
        LogsDeleteContent(
          title: 'Delete logs',
          message: 'Are you sure you want to delete all logs? This action cannot be undone.',
          deleteLabel: 'Delete',
          cancelLabel: 'Cancel',
          onDelete: () {
            Navigator.pop(context);
            updatePage(rows.clear);
            showSettingsFeedback(context, message: 'Logs deleted');
          },
          onCancel: () => Navigator.pop(context),
        ),
      );

  Future<void> _share(BuildContext context) {
    void preview(String action) {
      Navigator.pop(context);
      showAtlasNotice(context, '$action is simulated for sample logs.');
    }

    return showLogsSettingsSheet(
      context,
      LogsShareContent(
        shareLabel: 'Share',
        exportLabel: 'Export',
        onShare: () => preview('Sharing'),
        onExport: () => preview('Export'),
      ),
    );
  }

  Future<void> _copy(BuildContext context, String row) async {
    await Clipboard.setData(ClipboardData(text: row));
    if (context.mounted) {
      showAtlasNotice(context, 'Copied to clipboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AtlasNavigableFrame(
      entry: widget.entry,
      builder: (context) => StatefulBuilder(
        builder: (context, setPageState) {
          final needle = _appliedQuery.trim().toLowerCase();
          final visible = [
            for (final (time, level, message) in rows)
              if ((severities.isEmpty || severities.contains(level)) &&
                  _inDates(time) &&
                  _display(time, level, message).toLowerCase().contains(needle))
                (time, level, message),
          ];
          return LogSettingsPage(
            title: 'Logs',
            progress: const LogsLoadProgress(loading: false),
            deleteLabel: 'Delete',
            shareLabel: 'Share',
            filter: LogsFilterButton(
              label: 'Filter logs',
              active:
                  severities.isNotEmpty || dates != null || needle.isNotEmpty,
              onPressed: () => _filter(context, setPageState),
            ),
            onDelete: () => _delete(context, setPageState),
            onShare: () => _share(context),
            onBack: () =>
                AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
            viewer: LogsList(
              count: 'Showing ${visible.length} of ${rows.length} logs',
              expandAll: wrap,
              wrapLabel: 'Wrap all',
              collapseLabel: 'Collapse all',
              onToggleWrap: () => setPageState(() => wrap = !wrap),
              emptyMessage: rows.isEmpty
                  ? 'No logs yet'
                  : 'No logs match the active filters',
              onRefresh: simulateAtlasRefresh,
              lineCount: visible.length,
              lineAt: (index) {
                final (time, level, message) = visible[index];
                return (
                  key: ValueKey(time),
                  text: _display(time, level, message),
                  query: _appliedQuery,
                  severityColor: _color(context, level),
                  expandHint: 'Tap a log to expand it. Long press to copy.',
                  collapseHint: 'Tap to collapse. Long press to copy.',
                  onCopy: () => _copy(context, '$time\t$level\t$message'),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
