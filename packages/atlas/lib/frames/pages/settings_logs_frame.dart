import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:flutter/services.dart';
import 'package:logs_pages/logs_pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:settings_pages/settings_pages.dart' show showSettingsFeedback;

const _rows = [
  ('2026-12-09T09:44:18Z', 'CONFIG', 'Preferences loaded'),
  ('2026-12-09T09:43:02Z', 'WARNING', 'Tor connection unavailable'),
  ('2026-12-09T09:42:14Z', 'FINE', 'Wallet sync completed'),
];
const _levels = ['FINE', 'CONFIG', 'WARNING'];

abstract final class LogsFrameState {
  static const labels = {'ready': 'Logs', 'empty': 'No logs'};

  static bool accepts(String id) => RegExp(
    r'^(ready|empty)\|(wrap|collapse)\|[01]{3}\|[01]{3}\|(all|matching|outside)$',
  ).hasMatch(id);

  static List<String> read(String id) => switch (id) {
    'empty' => ['empty', 'collapse', '000', '111', 'all'],
    _ when accepts(id) => id.split('|'),
    _ => ['ready', 'collapse', '000', '111', 'all'],
  };
}

class SettingsLogsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsLogsFrame({required this.entry, super.key});

  List<String> _projection(BuildContext context) =>
      LogsFrameState.read(AtlasFixtureVariants.of(context, entry.id));

  void _select(BuildContext context, int field, String next) {
    final state = LogsFrameState.read(
      AtlasFixtureVariants.latest(context, entry.id) ?? 'ready',
    );
    state[field] = next;
    AtlasFixtureVariants.select(context, entry.id, state.join('|'));
  }

  Color _color(BuildContext context, String level) => switch (level) {
    'WARNING' => context.bull.warning,
    'FINE' => context.bull.success,
    _ => context.bull.textMuted,
  };

  String _display(String time, String level, String message) =>
      '$time | $level | $message';

  Future<void> _showFilter(BuildContext scope) => showLogsSettingsSheet(
    scope,
    AtlasFixtureVariants.following(scope, entry.id, (context, variant) {
      final state = LogsFrameState.read(variant);
      final levels = state[2];
      final dates = state[4];
      return LogsFilterContent<int>(
        severities: state.first == 'empty' ? const {} : _levels.asMap(),
        selectedSeverities: {
          for (var index = 0; index < _levels.length; index++)
            if (levels[index] == '1') index,
        },
        onSeverities: (selected) => _select(
          scope,
          2,
          [
            for (var index = 0; index < _levels.length; index++)
              selected.contains(index) ? '1' : '0',
          ].join(),
        ),
        onDate: () async {
          final date = DateTime(2026, 12, 9);
          final range = await showDateRangePicker(
            context: context,
            firstDate: DateTime(2020),
            lastDate: DateTime(2027),
          );
          if (scope.mounted && range != null) {
            _select(
              scope,
              4,
              !date.isBefore(range.start) && !date.isAfter(range.end)
                  ? 'matching'
                  : 'outside',
            );
          }
        },
        onClearDate: dates == 'all' ? null : () => _select(scope, 4, 'all'),
        onReset: levels == '000' && dates == 'all'
            ? null
            : () {
                _select(scope, 2, '000');
                _select(scope, 4, 'all');
              },
      );
    }),
  );

  void _search(BuildContext context, String query) {
    final needle = query.trim().toLowerCase();
    _select(
      context,
      3,
      [
        for (final (time, level, message) in _rows)
          _display(time, level, message).toLowerCase().contains(needle)
              ? '1'
              : '0',
      ].join(),
    );
  }

  Future<void> _delete(BuildContext context) => showLogsSettingsSheet(
    context,
    LogsDeleteContent(
      onDelete: () {
        Navigator.pop(context);
        _select(context, 0, 'empty');
        showSettingsFeedback(
          context,
          message: LogsLocalizations.of(context).logsDeletedMessage,
        );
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
        onShare: () => preview('Sharing'),
        onExport: () => preview('Export'),
      ),
    );
  }

  Future<void> _copy(BuildContext context, String row) async {
    await Clipboard.setData(ClipboardData(text: row));
    if (context.mounted) {
      showSettingsFeedback(
        context,
        message: LogsLocalizations.of(context).copiedToClipboardMessage,
      );
    }
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final state = _projection(context);
      final presence = state[0];
      final wrap = state[1];
      final levels = state[2];
      final matching = state[3];
      final dates = state[4];
      final copy = LogsLocalizations.of(context);
      final rows = presence == 'empty'
          ? const <(String, String, String)>[]
          : _rows;
      final visible = [
        if (dates != 'outside')
          for (final (index, row) in rows.indexed)
            if (matching[index] == '1' &&
                (levels == '000' || levels[_levels.indexOf(row.$2)] == '1'))
              row,
      ];
      return LogSettingsPage(
        progress: const LogsLoadProgress(loading: false),
        filter: LogsFilterButton(
          active: levels != '000' || dates != 'all',
          onPressed: () => _showFilter(context),
        ),
        onDelete: () => _delete(context),
        onShare: () => _share(context),
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        viewer: LogsList(
          search: LogsSearchField(onQuery: (query) => _search(context, query)),
          totalCount: rows.length,
          expandAll: wrap == 'wrap',
          onToggleWrap: () =>
              _select(context, 1, wrap == 'wrap' ? 'collapse' : 'wrap'),
          onRefresh: simulateAtlasRefresh,
          lineCount: visible.length,
          lineAt: (index) {
            final (time, level, message) = visible[index];
            return (
              key: ValueKey(time),
              text: _display(time, level, message),
              query: '',
              severityColor: _color(context, level),
              expandHint: copy.logsViewerExpandHint,
              collapseHint: copy.logsViewerCollapseHint,
              onCopy: () => _copy(context, '$time\t$level\t$message'),
            );
          },
        ),
      );
    },
  );
}
