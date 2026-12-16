import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:bull_logs/generated/l10n/logs_localizations.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_logs/src/domain/log_entry.dart';
import 'package:bull_logs/src/presentation/logs_cubit.dart';
import 'package:bull_logs/src/presentation/logs_state.dart';

import 'presentation/logs_failure_l10n.dart';

import 'package:bull_ui/bull_ui.dart';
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
  await BullBottomSheet.show<void>(
    context: context,
    child: BlocProvider.value(value: cubit, child: const _LogsFilterSheet()),
  );
}

final class _LogsFilterSheet extends StatefulWidget {
  const _LogsFilterSheet();

  @override
  State<_LogsFilterSheet> createState() => _LogsFilterSheetState();
}

final class _LogsFilterSheetState extends State<_LogsFilterSheet> {
  static const _searchDebounceDuration = Duration(milliseconds: 120);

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
      return AnimatedPadding(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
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
                children: LogSeverity.values
                    .where(
                      (severity) =>
                          severity != LogSeverity.unknown &&
                          availableSeverities.contains(severity),
                    )
                    .map(
                      (severity) =>
                          _buildSeverityChip(context, state, severity),
                    )
                    .toList(),
              ),
              const Gap(12),
              Row(
                children: [
                  Expanded(child: _buildDateButton(context, state)),
                  if (state.startDate != null || state.endDate != null) ...[
                    const Gap(4),
                    IconButton(
                      tooltip: LogsLocalizations.of(context)
                          .logsViewerClearFilter,
                      onPressed: () =>
                          context.read<LogsCubit>().setDateRange(null, null),
                      icon: Icon(Icons.clear, color: context.bull.primary),
                    ),
                  ],
                ],
              ),
              const Gap(12),
              BullInputText(
                uiKey: const ValueKey('logs-search'),
                controller: _searchController,
                value: _pendingQuery,
                onChanged: _onQueryChanged,
                hint: LogsLocalizations.of(context).logsViewerSearchHint,
              ),
            ],
          ),
        ),
      );
    },
  );

  void _onQueryChanged(String query) {
    _pendingQuery = query;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(_searchDebounceDuration, () {
      if (mounted) _cubit.setQuery(_pendingQuery);
    });
  }

  Widget _buildSeverityChip(
    BuildContext context,
    LogsState state,
    LogSeverity severity,
  ) {
    final selected = state.severities.contains(severity);
    final color = _colorForSeverity(context, severity);
    return BullFilterChip.selectable(
      key: ValueKey('log-severity-${severity.name}'),
      label: severity.name.toUpperCase(),
      selected: selected,
      selectionColor: color,
      onSelected: (_) => context.read<LogsCubit>().toggleSeverity(severity),
    );
  }

  Widget _buildDateButton(
    BuildContext context,
    LogsState state,
  ) => BullButton.secondary(
    size: BullButtonSize.small,
    width: double.infinity,
    label: state.startDate != null && state.endDate != null
        ? '${_formatDate(state.startDate!)} - ${_formatDate(state.endDate!)}'
        : LogsLocalizations.of(context).logsViewerFilterByDate,
    onPressed: () => _selectDateRange(context, state),
  );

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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(LogsLocalizations.of(context).copiedToClipboardMessage),
      ),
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
  await BullBottomSheet.show(
    context: context,
    child: Container(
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
              LogsLocalizations.of(context).logsViewerDeleteTitle,
              style: context.bullType.subtitle
                  .copyWith(fontWeight: FontWeight.w500)
                  .copyWith(color: context.bull.onSurface),
            ),
            const Gap(16),
            Text(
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
                  onPressed: () async {
                    final result = await context.read<LogsCubit>().delete();
                    if (!context.mounted) return;
                    context.pop();
                    switch (result) {
                      case Ok():
                        BullSnackBar.show(
                          context,
                          message: LogsLocalizations.of(context)
                              .logsDeletedMessage,
                        );
                      case Err(:final failure):
                        BullSnackBar.show(
                          context,
                          message: failure.toTranslated(context),
                        );
                    }
                  },
                  label: LogsLocalizations.of(context).logsViewerDeleteButton,
                ),
                BullButton.secondary(
                  size: BullButtonSize.small,
                  onPressed: context.pop,
                  label: LogsLocalizations.of(context).logsViewerCancelButton,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
