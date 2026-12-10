import 'package:bull_ui/pages.dart' show ImportWatchOnlyPage;
import 'package:wallet_import/src/import_navigation.dart';
import 'package:wallet_import/src/presentation/import_l10n.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_cubit.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_failure_l10n.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_state.dart';
import 'package:wallet_import/src/ui/watch_only/watch_only_details_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:go_router/go_router.dart';

class ImportWatchOnlyScreen extends StatelessWidget {
  final ImportWatchOnlyCubit Function() createCubit;
  final void Function(BuildContext) onImported;

  const ImportWatchOnlyScreen({
    super.key,
    required this.createCubit,
    required this.onImported,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => createCubit()..init(),
      child: BlocConsumer<ImportWatchOnlyCubit, ImportWatchOnlyState>(
        listener: (context, state) {
          if (state.imported) {
            onImported(context);
          }
          if (state.failure case final failure?) {
            BullSnackBar.show(context, message: failure.toTranslated(context));
          }
        },
        builder: (context, state) {
          final cubit = context.read<ImportWatchOnlyCubit>();
          final wallet = state.watchOnlyWallet;
          return ImportWatchOnlyPage(
            title: context.loc.importWatchOnlyTitle,
            pasteHint: context.loc.importWatchOnlyPasteHint,
            scanLabel: context.loc.importWatchOnlyScanQR,
            input: state.input,
            error: state.failure?.toTranslated(context),
            details: wallet == null
                ? null
                : WatchOnlyDetailsWidget(watchOnlyWallet: wallet),
            onBack: context.pop,
            onScan: () => ImportNavigation.replaceWithWatchOnlyScanner(context),
            onPaste: cubit.parsePastedInput,
          );
        },
      ),
    );
  }
}
