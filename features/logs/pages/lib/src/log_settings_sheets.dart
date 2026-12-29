import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/logs_localizations.dart';

Future<void> showLogsSettingsSheet(BuildContext context, Widget content) =>
    BullBottomSheet.show<void>(context: context, child: content);

/// Opens the levels and dates that narrow the logs.
class LogsFilterButton extends StatelessWidget {
  final bool active;
  final VoidCallback onPressed;

  const LogsFilterButton({
    super.key,
    required this.active,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => BullFilterButton(
    tooltip: LogsLocalizations.of(context).logsViewerFilter,
    active: active,
    onPressed: onPressed,
  );
}

/// The levels and dates that narrow the logs, applied as they change.
class LogsFilterContent<T extends Object> extends StatelessWidget {
  final Map<T, String> severities;
  final Set<T> selectedSeverities;
  final ValueChanged<Set<T>> onSeverities;
  final String? dateLabel;
  final VoidCallback onDate;
  final VoidCallback? onClearDate;

  /// Null while no filter is active.
  final VoidCallback? onReset;

  const LogsFilterContent({
    super.key,
    required this.severities,
    required this.selectedSeverities,
    required this.onSeverities,
    this.dateLabel,
    required this.onDate,
    required this.onClearDate,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final loc = LogsLocalizations.of(context);
    return BullFilterSheet(
      onReset: onReset,
      groups: [
        if (severities.isNotEmpty)
          BullFilterGroup<T>.multi(
            showAll: true,
            selected: selectedSeverities,
            options: severities,
            onChanged: onSeverities,
          ),
        const Gap(BullSpacing.md),
        Row(
          children: [
            Expanded(
              child: BullButton.secondary(
                size: BullButtonSize.small,
                width: double.infinity,
                label: dateLabel ?? loc.logsViewerFilterByDate,
                onPressed: onDate,
              ),
            ),
            if (onClearDate case final clear?) ...[
              const Gap(BullSpacing.xxs),
              IconButton(
                tooltip: loc.logsViewerClearFilter,
                onPressed: clear,
                icon: Icon(Icons.clear, color: context.bull.primary),
              ),
            ],
          ],
        ),
      ],
    );
  }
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

/// The search field above the logs. It keeps the draft and its debounce; the
/// host runs the search and owns the applied query.
class LogsSearchField extends StatefulWidget {
  final String initialQuery;
  final ValueChanged<String> onQuery;

  const LogsSearchField({
    super.key,
    this.initialQuery = '',
    required this.onQuery,
  });

  @override
  State<LogsSearchField> createState() => _LogsSearchFieldState();
}

class _LogsSearchFieldState extends State<LogsSearchField> {
  late String _query = widget.initialQuery;
  Timer? _pending;

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  void _update(String query, {Duration delay = logsSearchDebounceDuration}) {
    setState(() => _query = query);
    _pending?.cancel();
    _pending = Timer(delay, () => widget.onQuery(query));
  }

  @override
  Widget build(BuildContext context) => BullSearchBar(
    fieldKey: const ValueKey('logs-search'),
    hint: LogsLocalizations.of(context).logsViewerSearchHint,
    value: _query,
    clearTooltip: MaterialLocalizations.of(context).clearButtonTooltip,
    onChanged: _update,
    onCleared: () => _update('', delay: Duration.zero),
  );
}
