import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/transaction_history_frame.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show ExportTransactionsSheet;
import 'package:material_ui/material_ui.dart';

class ActivityExportFrame extends StatefulWidget {
  const ActivityExportFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<ActivityExportFrame> createState() => _ActivityExportFrameState();
}

class _ActivityExportFrameState extends State<ActivityExportFrame> {
  DateTime? _start;
  DateTime? _end;

  Future<void> _pickDate(
    BuildContext context,
    StateSetter setSheetState, {
    required bool start,
  }) async {
    final today = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: (start ? _start : _end) ?? today,
      firstDate: DateTime(2009),
      lastDate: today,
    );
    if (!context.mounted || date == null) return;
    setSheetState(() {
      if (start) {
        _start = date;
      } else {
        _end = date;
      }
    });
  }

  Future<void> _openExportSheet(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final format = MaterialLocalizations.of(sheetContext)
                .formatShortDate;
            final start = _start;
            final end = _end;
            return ExportTransactionsSheet(
              title: 'Transaction History',
              anyDateLabel: 'Any',
              exportLabel: 'Export CSV',
              loading: false,
              start: (
                label: 'Start date',
                value: start == null ? null : format(start),
                onTap: () =>
                    _pickDate(sheetContext, setSheetState, start: true),
                onClear: start == null
                    ? null
                    : () => setSheetState(() => _start = null),
              ),
              end: (
                label: 'End date',
                value: end == null ? null : format(end),
                onTap: () =>
                    _pickDate(sheetContext, setSheetState, start: false),
                onClear: end == null
                    ? null
                    : () => setSheetState(() => _end = null),
              ),
              onExport: () => Navigator.of(sheetContext).pop(),
            );
          },
        ),
      );

  @override
  Widget build(BuildContext context) => TransactionHistoryFrame(
    entry: widget.entry,
    openExportOnMount: _openExportSheet,
  );
}
