import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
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
    StateSetter setFixtureState, {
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
    setFixtureState(() {
      if (start) {
        _start = date;
      } else {
        _end = date;
      }
    });
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (_) => StatefulBuilder(builder: _buildFixture),
  );

  Widget _buildFixture(BuildContext context, StateSetter setFixtureState) {
    final format = MaterialLocalizations.of(context).formatShortDate;
    final start = _start;
    final end = _end;
    return ExportTransactionsPage(
      title: 'Transaction History',
      description: 'Export all your wallet transactions (Bitcoin, Liquid, Lightning and swaps) as a CSV file. Optionally filter by date range.',
      anyDateLabel: 'Any',
      exportLabel: 'Export CSV',
      loading: false,
      start: (
        label: 'Start date',
        value: start == null ? null : format(start),
        onTap: () => _pickDate(context, setFixtureState, start: true),
        onClear: start == null
            ? null
            : () => setFixtureState(() => _start = null),
      ),
      end: (
        label: 'End date',
        value: end == null ? null : format(end),
        onTap: () => _pickDate(context, setFixtureState, start: false),
        onClear: end == null ? null : () => setFixtureState(() => _end = null),
      ),
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'activity-list'),
      onExport: () {},
    );
  }
}
