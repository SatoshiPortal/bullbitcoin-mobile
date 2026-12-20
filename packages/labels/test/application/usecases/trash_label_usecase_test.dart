import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:labels/src/domain/labels_repository_port.dart';
import 'package:labels/src/domain/usecases/trash_label_usecase.dart';
import 'package:labels/src/domain/label_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockLabelsRepository extends Mock implements LabelsRepositoryPort {}

void main() {
  late _MockLabelsRepository repository;
  late TrashLabelUsecase usecase;

  setUp(() {
    repository = _MockLabelsRepository();
    usecase = TrashLabelUsecase(labelRepository: repository);
  });

  group('TrashLabelUsecase', () {
    test('maps a repository failure to a sanitized LabelFailure '
        'without leaking the raw exception', () async {
      when(() => repository.trash(any())).thenThrow(Exception('db locked'));

      final result = await usecase.execute(42);

      expect(result, isA<Err<void, LabelFailure>>());
      expect(
        (result as Err<void, LabelFailure>).failure,
        isA<LabelUnexpectedFailure>(),
      );
    });

    test('returns Ok on success', () async {
      when(() => repository.trash(any())).thenAnswer((_) async {});

      final result = await usecase.execute(42);

      expect(result, isA<Ok<void, LabelFailure>>());
    });

    test('keeps raw error text out of the persisted logs', () async {
      final directory = await Directory.systemTemp.createTemp('labels-trash-');
      addTearDown(() async {
        await log.flush();
        await directory.delete(recursive: true);
      });
      log = Logger.replace(directory: directory);
      when(() => repository.trash(any()))
          .thenThrow(StateError('sentinel-label-text'));

      final result = await usecase.execute(42);

      expect(
        (result as Err<void, LabelFailure>).failure.logMessage,
        'StateError',
      );
      final lines = await log.readLogs();
      expect(
        lines.where((line) => line.contains('Failed to trash label 42')),
        isNotEmpty,
      );
      for (final line in lines) {
        expect(line, isNot(contains('sentinel-label-text')));
      }
    });
  });
}
