import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:label_editor/src/domain/import_labels_from_file_usecase.dart';
import 'package:label_editor/src/presentation/cubit.dart';
import 'package:label_editor/src/presentation/label_failure_l10n.dart';
import 'package:label_editor/src/presentation/state.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';

import 'domain/export_labels_to_file_usecase.dart';
import 'label_editor_l10n.dart';

class Bip329LabelsView extends StatelessWidget {
  final ExportLabelsToFileUsecase exportLabels;
  final ImportLabelsFromFileUsecase importLabels;

  const Bip329LabelsView({
    super.key,
    required this.exportLabels,
    required this.importLabels,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => Bip329LabelsCubit(
        exportLabelsUsecase: exportLabels,
        importLabelsFromFileUsecase: importLabels,
      ),
      child: BlocConsumer<Bip329LabelsCubit, Bip329LabelsState>(
        listener: (context, state) {
          state.when(
            initial: () {},
            loading: () {},
            exportSuccess: () {
              BullSnackBar.show(
                context,
                message: context.labelLoc.bip329LabelsExportSuccess,
              );
            },
            importSuccess: (labelsCount) {
              BullSnackBar.show(
                context,
                message: labelsCount == 1
                    ? context.labelLoc.bip329LabelsImportSuccessSingular
                    : context.labelLoc.bip329LabelsImportSuccessPlural(
                        labelsCount,
                      ),
              );
            },
            error: (failure) {
              BullSnackBar.show(
                context,
                message: failure.toTranslated(context),
              );
            },
          );
        },
        builder: (context, state) {
          final cubit = context.read<Bip329LabelsCubit>();
          final copy = context.labelLoc;
          return LabelsPage(
            title: copy.bip329LabelsTitle,
            description: copy.bip329LabelsDescription,
            importLabel: copy.bip329LabelsImportButton,
            importSubtitle: copy.bip329LabelsImportSubtitle,
            exportLabel: copy.bip329LabelsExportButton,
            exportSubtitle: copy.bip329LabelsExportSubtitle,
            onBack: () => context.pop(),
            loading: state.maybeWhen(loading: () => true, orElse: () => false),
            onImport: () => cubit.importLabelsFromFile(LabelFormat.bip329),
            onExport: () => cubit.exportLabels(LabelFormat.bip329),
          );
        },
      ),
    );
  }
}
