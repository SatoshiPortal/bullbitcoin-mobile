import 'dart:convert';
import 'dart:typed_data';

import 'package:file_system/file_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_editor/src/domain/export_labels_to_file_usecase.dart';
import 'package:labels/labels.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

class _MockLabels extends Mock implements Labels {}

class _FakeFileSystem extends Fake implements FileSystem {
  final Result<bool, FileSystemFailure> saveResult;
  int saveCalls = 0;
  String? savedFilename;
  Uint8List? savedBytes;

  _FakeFileSystem([this.saveResult = const Ok(true)]);

  @override
  Future<Result<bool, FileSystemFailure>> save({
    required String filename,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async {
    saveCalls++;
    savedFilename = filename;
    savedBytes = bytes;
    return saveResult;
  }
}

void main() {
  late _MockLabels labels;

  setUp(() {
    labels = _MockLabels();
  });

  ExportLabelsToFileUsecase build(_FakeFileSystem fileSystem) =>
      ExportLabelsToFileUsecase(labels: labels, fileSystem: fileSystem);

  test(
    'returns LabelsExportEmptyFailure and never saves when export is empty',
    () async {
      final fileSystem = _FakeFileSystem();
      when(() => labels.exportLabels(LabelFormat.bip329))
          .thenAnswer((_) async => const Ok(''));

      final result = await build(fileSystem).execute(LabelFormat.bip329);

      expect(
        (result as Err<bool, LabelFailure>).failure,
        isA<LabelsExportEmptyFailure>(),
      );
      expect(fileSystem.saveCalls, 0);
    },
  );

  test('returns LabelsExportEmptyFailure and never saves when export is whitespace only', () async {
    final fileSystem = _FakeFileSystem();
    when(() => labels.exportLabels(LabelFormat.bip329))
        .thenAnswer((_) async => const Ok('  \n\t  '));

    final result = await build(fileSystem).execute(LabelFormat.bip329);

    expect(
      (result as Err<bool, LabelFailure>).failure,
      isA<LabelsExportEmptyFailure>(),
    );
    expect(fileSystem.saveCalls, 0);
  });

  test('saves UTF-8 JSONL bytes when labels exist', () async {
    const jsonl = '{"type":"tx","ref":"abc","label":"rent"}';
    final fileSystem = _FakeFileSystem();
    when(() => labels.exportLabels(LabelFormat.bip329))
        .thenAnswer((_) async => const Ok(jsonl));

    final result = await build(fileSystem).execute(LabelFormat.bip329);

    expect((result as Ok<bool, LabelFailure>).value, isTrue);
    expect(fileSystem.saveCalls, 1);
    expect(fileSystem.savedFilename, startsWith('bull_labels_'));
    expect(fileSystem.savedFilename, endsWith('.jsonl'));
    final bytes = fileSystem.savedBytes;
    if (bytes == null) fail('expected saved bytes');
    expect(utf8.decode(bytes), jsonl);
  });

  test('preserves frozen-only exports that produce non-empty JSONL', () async {
    const jsonl =
        '{"type":"output","ref":"txid:0","label":"","spendable":false}';
    final fileSystem = _FakeFileSystem();
    when(() => labels.exportLabels(LabelFormat.bip329))
        .thenAnswer((_) async => const Ok(jsonl));

    final result = await build(fileSystem).execute(LabelFormat.bip329);

    expect((result as Ok<bool, LabelFailure>).value, isTrue);
    expect(fileSystem.saveCalls, 1);
    final bytes = fileSystem.savedBytes;
    if (bytes == null) fail('expected saved bytes');
    expect(utf8.decode(bytes), jsonl);
  });

  test('returns false when the user cancels the save dialog', () async {
    const jsonl = '{"type":"tx","ref":"abc","label":"rent"}';
    final fileSystem = _FakeFileSystem(const Ok(false));
    when(() => labels.exportLabels(LabelFormat.bip329))
        .thenAnswer((_) async => const Ok(jsonl));

    final result = await build(fileSystem).execute(LabelFormat.bip329);

    expect((result as Ok<bool, LabelFailure>).value, isFalse);
    expect(fileSystem.saveCalls, 1);
  });

  test('forwards an export failure without reaching the file system', () async {
    final fileSystem = _FakeFileSystem();
    when(() => labels.exportLabels(LabelFormat.bip329))
        .thenAnswer((_) async => const Err(LabelsExportFailure()));

    final result = await build(fileSystem).execute(LabelFormat.bip329);

    expect(
      (result as Err<bool, LabelFailure>).failure,
      isA<LabelsExportFailure>(),
    );
    expect(fileSystem.saveCalls, 0);
  });

  test('maps a file save failure to LabelsExportFailure', () async {
    const jsonl = '{"type":"tx","ref":"abc","label":"rent"}';
    final fileSystem = _FakeFileSystem(
      const Err(FileSystemSaveFailure('disk full')),
    );
    when(() => labels.exportLabels(LabelFormat.bip329))
        .thenAnswer((_) async => const Ok(jsonl));

    final result = await build(fileSystem).execute(LabelFormat.bip329);

    final failure = (result as Err<bool, LabelFailure>).failure;
    expect(failure, isA<LabelsExportFailure>());
    expect(failure.logMessage, isNull);
  });
}
