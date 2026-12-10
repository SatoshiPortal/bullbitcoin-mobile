import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_cubit.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_state.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';

class ExportTransactionsScreen extends StatefulWidget {
  const ExportTransactionsScreen({super.key});

  @override
  State<ExportTransactionsScreen> createState() =>
      _ExportTransactionsScreenState();
}

class _ExportTransactionsScreenState extends State<ExportTransactionsScreen> {
  DateTime? _startDate;
  DateTime? _endDate;

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final initial = (isStart ? _startDate : _endDate) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2009),
      lastDate: now,
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocConsumer<ExportTransactionsCubit, ExportTransactionsState>(
    listener: (context, state) {
      state.mapOrNull(
        success: (_) => BullSnackBar.show(
          context,
          message: context.loc.exportTransactionsSuccess,
        ),
        failure: (state) => BullSnackBar.show(
          context,
          message: state.failure.toTranslated(context),
        ),
      );
    },
    builder: (context, state) {
      final cubit = context.read<ExportTransactionsCubit>();
      final loc = context.loc;
      final start = _startDate;
      final end = _endDate;
      final format = MaterialLocalizations.of(context).formatShortDate;
      final loading = state.maybeMap(loading: (_) => true, orElse: () => false);
      return ExportTransactionsPage(
        title: loc.transactionHistoryTitle,
        description: loc.exportTransactionsDescription,
        anyDateLabel: loc.exportTransactionsAnyDate,
        exportLabel: loc.exportTransactionsButton,
        loading: loading,
        start: (
          label: loc.exportTransactionsStartDate,
          value: start == null ? null : format(start),
          onTap: () => _pickDate(isStart: true),
          onClear: start == null
              ? null
              : () => setState(() => _startDate = null),
        ),
        end: (
          label: loc.exportTransactionsEndDate,
          value: end == null ? null : format(end),
          onTap: () => _pickDate(isStart: false),
          onClear: end == null ? null : () => setState(() => _endDate = null),
        ),
        onBack: () => context.pop(),
        onExport: () async {
          if (loading) return;
          await cubit.exportCsv(start: _startDate, end: _endDate);
        },
      );
    },
  );
}
