import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullBottomSheet, BullSnackBar, BullSpacing, BullText, BullTypographyX;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_cubit.dart';
import 'package:transactions/src/presentation/blocs/export/export_transactions_state.dart';
import 'package:transactions/src/presentation/transaction_failure_l10n.dart';
import 'package:transactions/src/presentation/transactions_localizations_x.dart';

Future<void> showExportTransactionsSheet(
  BuildContext context, {
  required ExportTransactionsCubit Function() createCubit,
}) => BullBottomSheet.show<void>(
  context: context,
  child: BlocProvider(
    create: (_) => createCubit(),
    child: const _ExportTransactionsSheetView(),
  ),
);

Future<DateTime?> _pickExportDate(
  BuildContext context, {
  required bool isStart,
  required DateTime? current,
}) {
  final now = DateTime.now();
  final initial = current ?? now;
  final loc = context.loc;
  final title = isStart
      ? loc.exportTransactionsStartDate
      : loc.exportTransactionsEndDate;
  return BullBottomSheet.show<DateTime>(
    context: context,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          BullSpacing.page,
          BullSpacing.sm,
          BullSpacing.page,
          BullSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: BullText(title, style: context.bullType.title),
            ),
            CalendarDatePicker(
              initialDate: initial,
              firstDate: DateTime(2009),
              lastDate: now,
              onDateChanged: (date) => Navigator.pop(context, date),
            ),
          ],
        ),
      ),
    ),
  );
}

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

  Future<void> _pickDate({required bool isStart}) async {
    final picked = await _pickExportDate(
      context,
      isStart: isStart,
      current: isStart ? _startDate : _endDate,
    );
    if (picked == null || !mounted) return;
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
      final loc = context.loc;
      final start = _startDate;
      final end = _endDate;
      final format = MaterialLocalizations.of(context).formatShortDate;
      final loading = state.maybeMap(loading: (_) => true, orElse: () => false);
      return ExportTransactionsSheet(
        title: loc.transactionHistoryTitle,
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
        onExport: () async {
          if (loading) return;
          await cubit.exportCsv(start: _startDate, end: _endDate);
        },
      );
    },
  );
}

class ExportTransactionsView extends StatefulWidget {
  const ExportTransactionsView({super.key});

  @override
  State<ExportTransactionsView> createState() => _ExportTransactionsViewState();
}

class _ExportTransactionsViewState extends State<ExportTransactionsView> {
  DateTime? _startDate;
  DateTime? _endDate;

  Future<void> _pickDate({required bool isStart}) async {
    final picked = await _pickExportDate(
      context,
      isStart: isStart,
      current: isStart ? _startDate : _endDate,
    );
    if (picked == null || !mounted) return;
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
