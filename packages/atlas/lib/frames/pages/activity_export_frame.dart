import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ActivityExportFrame extends StatelessWidget {
  const ActivityExportFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: (_) => const _ExportFixture());
}

class _ExportFixture extends StatefulWidget {
  const _ExportFixture();

  @override
  State<_ExportFixture> createState() => _ExportFixtureState();
}

class _ExportFixtureState extends State<_ExportFixture> {
  DateTime? _start;
  DateTime? _end;

  Future<void> _pickDate({required bool start}) async {
    final today = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: (start ? _start : _end) ?? today,
      firstDate: DateTime(2009),
      lastDate: today,
    );
    if (!mounted || date == null) return;
    setState(() {
      if (start) {
        _start = date;
      } else {
        _end = date;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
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
        onTap: () => _pickDate(start: true),
        onClear: start == null ? null : () => setState(() => _start = null),
      ),
      end: (
        label: 'End date',
        value: end == null ? null : format(end),
        onTap: () => _pickDate(start: false),
        onClear: end == null ? null : () => setState(() => _end = null),
      ),
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'activity-list'),
      onExport: () {},
    );
  }
}
