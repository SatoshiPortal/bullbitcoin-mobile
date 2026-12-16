import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class SettingsLogsFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsLogsFrame({required this.entry, super.key});

  @override
  State<SettingsLogsFrame> createState() => _SettingsLogsFrameState();
}

class _SettingsLogsFrameState extends State<SettingsLogsFrame> {
  bool wrap = false;
  bool warningOnly = false;

  void _previewOnly(BuildContext context) => showAtlasNotice(
    context,
    'These sample logs are not stored on this device.',
  );

  Future<void> _copy(BuildContext context, String row) async {
    await Clipboard.setData(ClipboardData(text: row));
    if (context.mounted) {
      showAtlasNotice(context, 'Copied to clipboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    const rows = [
      ('09:42:14', 'FINE', 'Wallet sync completed', 'logs/bull-2026-12-09.tsv'),
      (
        '09:43:02',
        'WARNING',
        'Tor connection unavailable',
        'logs/bull-2026-12-09.tsv',
      ),
      ('09:44:18', 'CONFIG', 'Preferences loaded', 'logs/bull-2026-12-09.tsv'),
    ];
    return AtlasNavigableFrame(
      entry: widget.entry,
      builder: (context) => StatefulBuilder(
        builder: (context, setPageState) {
          final visible = warningOnly
              ? rows.where((row) => row.$2 == 'WARNING').toList()
              : rows;
          return LogSettingsPage(
            title: 'Logs',
            deleteLabel: 'Delete',
            shareLabel: 'Share',
            filter: LogsFilterButton(
              label: 'Filter logs',
              active: warningOnly,
              onPressed: () => setPageState(() => warningOnly = !warningOnly),
            ),
            onDelete: () => _previewOnly(context),
            onShare: () => _previewOnly(context),
            onBack: () =>
                AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
            viewer: LogsList(
              count: 'Showing ${visible.length} of ${rows.length} logs',
              expandAll: wrap,
              wrapLabel: 'Wrap all',
              collapseLabel: 'Collapse all',
              onToggleWrap: () => setPageState(() => wrap = !wrap),
              emptyMessage: 'No logs match the current filters.',
              onRefresh: () async {},
              lineCount: visible.length,
              lineAt: (index) {
                final (time, level, message, path) = visible[index];
                return (
                  key: ValueKey(time),
                  text: '$time [$level] $message · $path',
                  query: '',
                  severityColor: switch (level) {
                    'WARNING' => context.bull.warning,
                    'FINE' => context.bull.success,
                    _ => context.bull.textMuted,
                  },
                  expandHint: 'Tap a log to expand it. Long press to copy.',
                  collapseHint: 'Tap to collapse. Long press to copy.',
                  onCopy: () =>
                      _copy(context, '$time [$level] $message · $path'),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
