import 'dart:typed_data';

import 'package:bull_ui/bull_ui.dart'
    show BullSnackBar, bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:file_system/file_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_editor/label_editor.dart';
import 'package:label_editor/src/bip329_labels_view.dart';
import 'package:label_editor/src/domain/export_labels_to_file_usecase.dart';
import 'package:label_editor/src/domain/import_labels_from_file_usecase.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

class _MockLabels extends Mock implements Labels {}

class _FakeFileSystem extends Fake implements FileSystem {
  int saveCalls = 0;

  @override
  Future<Result<bool, FileSystemFailure>> save({
    required String filename,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async {
    saveCalls++;
    return const Ok(true);
  }
}

void main() {
  testWidgets(
    'exporting with no labels shows a snackbar instead of opening the save picker',
    (tester) async {
      final labels = _MockLabels();
      final fileSystem = _FakeFileSystem();
      when(() => labels.exportLabels(LabelFormat.bip329))
          .thenAnswer((_) async => const Ok(''));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: [
            LabelEditorLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: LabelEditorLocalizations.supportedLocales,
          home: Bip329LabelsView(
            exportLabels: ExportLabelsToFileUsecase(
              labels: labels,
              fileSystem: fileSystem,
            ),
            importLabels: ImportLabelsFromFileUsecase(
              labels: labels,
              fileSystem: fileSystem,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Export labels'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('No labels to export.'), findsOneWidget);
      expect(fileSystem.saveCalls, 0);

      BullSnackBar.dismiss();
      await tester.pumpAndSettle();
    },
  );
}
