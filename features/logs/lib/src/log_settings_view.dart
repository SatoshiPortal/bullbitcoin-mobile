import 'package:bull_logs/generated/l10n/logs_localizations.dart';
import 'package:bull_ui/pages.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_logs/src/share_logs_bottom_sheet.dart';
import 'package:bull_logs/src/presentation/logs_cubit.dart';
import 'package:bull_logs/src/presentation/logs_state.dart';

import 'log_viewer_widget.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show ModalRoute;

class LogSettingsView extends StatelessWidget {
  const LogSettingsView({super.key});

  @override
  Widget build(BuildContext context) => const _LogSettingsView();
}

final class _LogSettingsView extends StatelessWidget {
  const _LogSettingsView();

  @override
  Widget build(BuildContext context) => LogSettingsPage(
    onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
        ? () => Navigator.maybePop(context)
        : null,
    title: LogsLocalizations.of(context).logSettingsLogsTitle,
    progress: BlocSelector<LogsCubit, LogsState, bool>(
      selector: (state) => state.status == LogsStatus.loading,
      builder: (context, loading) => BullFadingLinearProgress(
        trigger: loading,
        backgroundColor: context.bull.background,
        foregroundColor: context.bull.primary,
      ),
    ),
    deleteLabel: LogsLocalizations.of(context).logsViewerDeleteButton,
    onDelete: () => showConfirmDeleteLogsBottomSheet(context),
    filter: BlocBuilder<LogsCubit, LogsState>(
      buildWhen: (previous, current) =>
          previous.query != current.query ||
          previous.severities != current.severities ||
          previous.startDate != current.startDate ||
          previous.endDate != current.endDate,
      builder: (context, state) => LogsFilterButton(
        label: LogsLocalizations.of(context).logsViewerFilter,
        active:
            state.query.isNotEmpty ||
            state.severities.isNotEmpty ||
            state.startDate != null ||
            state.endDate != null,
        onPressed: () => showLogsFilterSheet(context),
      ),
    ),
    shareLabel: LogsLocalizations.of(context).logsViewerShareButton,
    onShare: () => _showShareSheet(context),
    viewer: const LogsViewerWidget(),
  );

  Future<void> _showShareSheet(BuildContext context) => showLogsShareSheet(
    context: context,
    onShare: () => _share(context),
    onExport: () => _export(context),
  );

  Future<void> _share(BuildContext context) async {
    final cubit = context.read<LogsCubit>();
    final result = await cubit.share(cubit.state.visibleEntries);
    if (!context.mounted) return;
    if (result case Err()) {
      BullSnackBar.show(
        context,
        message: LogsLocalizations.of(context).logsShareFailedMessage,
      );
    }
  }

  Future<void> _export(BuildContext context) async {
    final cubit = context.read<LogsCubit>();
    final result = await cubit.export(cubit.state.visibleEntries);
    if (!context.mounted) return;
    switch (result) {
      case Ok(value: final saved):
        if (!saved) return;
        BullSnackBar.show(
          context,
          message: LogsLocalizations.of(context).logsExportedMessage,
        );
      case Err():
        BullSnackBar.show(
          context,
          message: LogsLocalizations.of(context).logsExportFailedMessage,
        );
    }
  }
}
