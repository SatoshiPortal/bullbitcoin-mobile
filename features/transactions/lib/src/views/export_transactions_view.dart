import 'package:transactions_pages/transactions_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_cubit.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_state.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';

Future<void> showExportTransactionsSheet(
  BuildContext context, {
  required ExportTransactionsCubit Function() createCubit,
}) => ExportTransactionsSheet.show<void>(
  context: context,
  builder: (_) => BlocProvider(
    create: (_) => createCubit(),
    child: const _ExportTransactionsSheetView(),
  ),
);

class _ExportTransactionsSheetView extends StatefulWidget {
  const _ExportTransactionsSheetView();

  @override
  State<_ExportTransactionsSheetView> createState() =>
      _ExportTransactionsSheetViewState();
}

class _ExportTransactionsSheetViewState
    extends State<_ExportTransactionsSheetView> {
  DateTime? _startDate;
  DateTime? _endDate;

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<ExportTransactionsCubit, ExportTransactionsState>(
        listener: (context, state) {
          state.mapOrNull(
            success: (_) {
              final message = context.loc.exportTransactionsSuccess;
              Navigator.of(context).pop();
              BullSnackBar.show(context, message: message);
            },
            failure: (state) => BullSnackBar.show(
              context,
              message: state.failure.toTranslated(context),
            ),
          );
        },
        builder: (context, state) {
          final cubit = context.read<ExportTransactionsCubit>();
          final loading = state.maybeMap(
            loading: (_) => true,
            orElse: () => false,
          );
          return ExportTransactionsSheet(
            start: _startDate,
            end: _endDate,
            loading: loading,
            onChanged: (start, end) => setState(() {
              _startDate = start;
              _endDate = end;
            }),
            onExport: () async {
              if (loading) return;
              await cubit.exportCsv(start: _startDate, end: _endDate);
            },
          );
        },
      );
}
