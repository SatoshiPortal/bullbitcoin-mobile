import 'package:bull_ui/bull_ui.dart';

import 'dart:async';

import 'package:logs_pages/logs_pages.dart'
    show
        LogsDeleteContent,
        LogsFilterContent,
        LogsList,
        logsSearchDebounceDuration,
        showLogsSettingsSheet;

import 'package:bull_logs/generated/l10n/logs_localizations.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_logs/src/domain/log_entry.dart';
import 'package:bull_logs/src/presentation/logs_cubit.dart';
import 'package:bull_logs/src/presentation/logs_state.dart';

import 'presentation/logs_failure_l10n.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class LogsViewerWidget extends StatefulWidget {
  const LogsViewerWidget({super.key});

  @override
  State<LogsViewerWidget> createState() => _LogsViewerWidgetState();
}

class _LogsViewerWidgetState extends State<LogsViewerWidget> {
  bool _expandAll = false;

  @override
  Widget build(BuildContext context) {
    // The diagnostic console intentionally stays dark in both app themes so
    // severity colors keep a stable, high-contrast meaning.
    final state = context.watch<LogsCubit>().state;
    if (state.status == LogsStatus.loading) {
      return ColoredBox(
        color: context.bull.background,
        child: const SizedBox.expand(),
      );
    }
    if (state.status == LogsStatus.failure) {
      return ColoredBox(
        color: context.bull.background,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                state.failure!.toTranslated(context),
                style: TextStyle(color: context.bull.onSurface),
              ),
              const Gap(12),
              BullButton.primary(
                size: BullButtonSize.small,
                key: const ValueKey('logs-retry'),
                label: LogsLocalizations.of(context).retry,
                onPressed: () => _refreshLogs(context),
              ),
            ],
          ),
        ),
      );
    }

    final loc = LogsLocalizations.of(context);
    return LogsList(
      count: loc.logsViewerShowingCount(
        state.visibleEntries.length,
        state.entries.length,
      ),
      expandAll: _expandAll,
      wrapLabel: loc.logsViewerWrapAll,
      collapseLabel: loc.logsViewerCollapseAll,
      onToggleWrap: () => setState(() => _expandAll = !_expandAll),
      onRefresh: () => _refreshLogs(context),
      emptyMessage: state.entries.isEmpty
          ? loc.logsViewerEmpty
          : loc.logsViewerNoMatches,
      lineCount: state.visibleEntries.length,
      lineAt: (index) {
        final entry = state.visibleEntries[index];
        return (
          key: ObjectKey(entry),
          text: entry.displayText,
          query: state.query,
          severityColor: _colorForSeverity(context, entry.severity),
          expandHint: loc.logsViewerExpandHint,
          collapseHint: loc.logsViewerCollapseHint,
          onCopy: () => _copyLogLine(context, entry),
        );
      },
    );
  }

  Future<void> _refreshLogs(BuildContext context) async {
    final result = await context.read<LogsCubit>().refresh();
    if (!context.mounted) return;
    if (result case Err(:final failure)) {
      BullSnackBar.show(context, message: failure.toTranslated(context));
    }
  }
}

Future<void> showLogsFilterSheet(BuildContext context) async {
  final cubit = context.read<LogsCubit>();
  await showLogsSettingsSheet(
    context,
    BlocProvider.value(value: cubit, child: const _LogsFilterSheet()),
  );
}

final class _LogsFilterSheet extends StatefulWidget {
  const _LogsFilterSheet();

  @override
  State<_LogsFilterSheet> createState() => _LogsFilterSheetState();
}

final class _LogsFilterSheetState extends State<_LogsFilterSheet> {
  late final LogsCubit _cubit;
  late final TextEditingController _searchController;
  Timer? _searchDebounce;
  late String _pendingQuery;

  @override
  void initState() {
    super.initState();
    _cubit = context.read<LogsCubit>();
    _pendingQuery = _cubit.state.query;
    _searchController = TextEditingController(text: _pendingQuery);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    if (_pendingQuery != _cubit.state.query) {
      _cubit.setQuery(_pendingQuery);
    }
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<LogsCubit, LogsState>(
    buildWhen: (previous, current) =>
        previous.entries != current.entries ||
        previous.severities != current.severities ||
        previous.startDate != current.startDate ||
        previous.endDate != current.endDate,
    builder: (context, state) {
      final availableSeverities = state.entries
          .map((entry) => entry.severity)
          .toSet();
      final loc = LogsLocalizations.of(context);
      final (start, end) = (state.startDate, state.endDate);
      return LogsFilterContent(
        severities: [
          for (final severity in LogSeverity.values)
            if (severity != LogSeverity.unknown &&
                availableSeverities.contains(severity))
              (
                id: severity.name,
                label: severity.name.toUpperCase(),
                selected: state.severities.contains(severity),
                color: _colorForSeverity(context, severity),
                onToggle: () => _cubit.toggleSeverity(severity),
              ),
        ],
        dateLabel: start != null && end != null
            ? '${_formatDate(start)} - ${_formatDate(end)}'
            : loc.logsViewerFilterByDate,
        onDate: () => _selectDateRange(context, state),
        clearDateLabel: loc.logsViewerClearFilter,
        onClearDate: start != null || end != null
            ? () => _cubit.setDateRange(null, null)
            : null,
        controller: _searchController,
        query: _pendingQuery,
        onQuery: _onQueryChanged,
        searchHint: loc.logsViewerSearchHint,
      );
    },
  );

  void _onQueryChanged(String query) {
    _pendingQuery = query;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(logsSearchDebounceDuration, () {
      if (mounted) _cubit.setQuery(_pendingQuery);
    });
  }

  Future<void> _selectDateRange(BuildContext context, LogsState state) async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: state.startDate == null
          ? null
          : DateTimeRange(
              start: state.startDate!,
              end: state.endDate ?? state.startDate!,
            ),
    );
    if (!context.mounted || range == null) return;
    context.read<LogsCubit>().setDateRange(range.start, range.end);
  }

  String _formatDate(DateTime date) => '${date.day}/${date.month}/${date.year}';
}

Future<void> _copyLogLine(BuildContext context, LogEntry entry) async {
  await Clipboard.setData(ClipboardData(text: entry.rawLine));
  if (context.mounted) {
    BullSnackBar.show(
      context,
      message: LogsLocalizations.of(context).copiedToClipboardMessage,
    );
  }
}

Color _colorForSeverity(BuildContext context, LogSeverity severity) =>
    switch (severity) {
      LogSeverity.finest => context.bull.success.withValues(alpha: 0.5),
      LogSeverity.finer => context.bull.success.withValues(alpha: 0.7),
      LogSeverity.fine => context.bull.success,
      LogSeverity.config => context.bull.textMuted,
      LogSeverity.info => context.bull.info,
      LogSeverity.warning => context.bull.warning,
      LogSeverity.severe => context.bull.error,
      LogSeverity.shout => context.bull.primary,
      LogSeverity.unknown => context.bull.textMuted,
    };

Future<void> showConfirmDeleteLogsBottomSheet(BuildContext context) async {
  final loc = LogsLocalizations.of(context);
  await showLogsSettingsSheet(
    context,
    LogsDeleteContent(
      title: loc.logsViewerDeleteTitle,
      message: loc.logsViewerDeleteConfirmation,
      deleteLabel: loc.logsViewerDeleteButton,
      cancelLabel: loc.logsViewerCancelButton,
      onCancel: context.pop,
      onDelete: () async {
        final result = await context.read<LogsCubit>().delete();
        if (!context.mounted) return;
        context.pop();
        switch (result) {
          case Ok():
            BullSnackBar.show(context, message: loc.logsDeletedMessage);
          case Err(:final failure):
            BullSnackBar.show(context, message: failure.toTranslated(context));
        }
      },
    ),
  );
}
