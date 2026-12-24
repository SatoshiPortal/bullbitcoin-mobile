import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/transaction_history_frame.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:material_ui/material_ui.dart';

/// Activity with the export sheet opened over it, as the app opens it.
///
/// The sheet reports its range by choosing the matching fixed variant, so the
/// reviewer sees each state of the date fields.
class ActivityExportFrame extends StatelessWidget {
  const ActivityExportFrame({required this.entry, super.key});

  final AtlasEntry entry;

  static final _start = DateTime(2024, 1, 15);
  static final _end = DateTime(2024, 6, 30);

  Future<void> _openExportSheet(BuildContext context) =>
      ExportTransactionsSheet.show<void>(
        context: context,
        builder: (sheetContext) {
          final variant = AtlasFixtureVariants.of(sheetContext, entry.id);
          return ExportTransactionsSheet(
            start: switch (variant) {
              'start' || 'range' => _start,
              _ => null,
            },
            end: switch (variant) {
              'end' || 'range' => _end,
              _ => null,
            },
            loading: variant == 'loading',
            onChanged: (start, end) => AtlasFixtureVariants.select(
              sheetContext,
              entry.id,
              switch ((start, end)) {
                (null, null) => 'ready',
                (_?, null) => 'start',
                (null, _?) => 'end',
                _ => 'range',
              },
            ),
            onExport: () => Navigator.of(sheetContext).pop(),
          );
        },
      );

  @override
  Widget build(BuildContext context) => TransactionHistoryFrame(
    entry: entry,
    variantId: 'activity-export-list',
    openExportOnMount: _openExportSheet,
  );
}
