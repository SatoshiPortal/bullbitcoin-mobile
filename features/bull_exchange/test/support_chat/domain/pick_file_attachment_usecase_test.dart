import 'dart:typed_data';

import 'package:bull_exchange/src/support_chat/domain/exchange_support_chat_failure.dart';
import 'package:bull_exchange/src/support_chat/domain/usecases/pick_file_attachment_usecase.dart';
import 'package:file_system/file_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

/// Answers the picker and reader with fixed outcomes.
class _StubFileSystem extends Fake implements FileSystem {
  final Result<PickedDocument?, FileSystemFailure> picked;
  final Result<void, FileSystemFailure> cleared;
  int clears = 0;

  _StubFileSystem(this.picked, {this.cleared = const Ok(null)});

  @override
  Future<Result<void, FileSystemFailure>> clearTemporaryFiles() async {
    clears++;
    return cleared;
  }

  @override
  Future<Result<PickedDocument?, FileSystemFailure>> pick({
    List<String> allowedExtensions = const [],
  }) async => picked;

  @override
  Future<Result<Uint8List, FileSystemFailure>> read(
    PickedDocument document, {
    required int maxBytes,
  }) async {
    final bytes = (document as _Document).bytes;
    if (bytes == null) return const Err(FileSystemReadFailure('io'));
    if (bytes.length > maxBytes) return const Err(FileSystemTooLargeFailure());
    return Ok(Uint8List.fromList(bytes));
  }
}

class _Document extends Fake implements PickedDocument {
  @override
  final String name;
  @override
  final String? extension;
  final List<int>? bytes;

  _Document({
    this.name = 'statement.pdf',
    this.extension = 'pdf',
    this.bytes = const [1, 2, 3],
  });
}

void main() {
  final now = DateTime(2026, 12, 18, 10, 40);
  PickFileAttachmentUsecase usecase(
    Result<PickedDocument?, FileSystemFailure> picked,
  ) => PickFileAttachmentUsecase(
    fileSystem: _StubFileSystem(picked),
    now: () => now,
  );

  test('turns the picked document into one attachment', () async {
    final result = await usecase(Ok(_Document())).execute();

    final attachment = (result as Ok).value.single;
    expect(attachment.fileName, 'statement.pdf');
    expect(attachment.fileType, 'application/pdf');
    expect(attachment.fileSize, 3);
    expect(attachment.fileData, [1, 2, 3]);
    expect(attachment.createdAt, now);
  });

  test('a dismissed picker attaches nothing and is not a failure', () async {
    final result = await usecase(const Ok(null)).execute();

    expect((result as Ok).value, isEmpty);
  });

  test('an unknown extension is sent as a generic binary file', () async {
    final result = await usecase(
      Ok(_Document(name: 'trace.bin', extension: 'bin')),
    ).execute();

    expect((result as Ok).value.single.fileType, 'application/octet-stream');
  });

  test('a path-like name is reduced to its last segment', () async {
    final result = await usecase(Ok(_Document(name: '../../secret.pdf')))
        .execute();

    expect((result as Ok).value.single.fileName, 'secret.pdf');
  });

  test('a file over the limit is refused as too large', () async {
    final result = await usecase(
      Ok(
        _Document(
          bytes: List.filled(PickFileAttachmentUsecase.maxFileSizeBytes + 1, 0),
        ),
      ),
    ).execute();

    expect((result as Err).failure, isA<AttachmentTooLargeFailure>());
  });

  test('picker, read and empty-file problems are pick failures', () async {
    final pickFailed = await usecase(const Err(FileSystemPickFailure('x')))
        .execute();
    final unreadable = await usecase(Ok(_Document(bytes: null))).execute();
    final empty = await usecase(Ok(_Document(bytes: const []))).execute();

    for (final result in [pickFailed, unreadable, empty]) {
      expect((result as Err).failure, isA<PickFilesFailure>());
    }
  });

  group('picker copies', () {
    Future<_StubFileSystem> run(
      Result<PickedDocument?, FileSystemFailure> picked, {
      Result<void, FileSystemFailure> cleared = const Ok(null),
    }) async {
      final fileSystem = _StubFileSystem(picked, cleared: cleared);
      // Only the cleanup is under test here; the result has its own tests.
      final _ = await PickFileAttachmentUsecase(
        fileSystem: fileSystem,
        now: () => now,
      ).execute();
      return fileSystem;
    }

    test('are cleared after a successful pick', () async {
      expect((await run(Ok(_Document()))).clears, 1);
    });

    test('are cleared when the file is too large', () async {
      final fileSystem = await run(
        Ok(
          _Document(
            bytes: List.filled(
              PickFileAttachmentUsecase.maxFileSizeBytes + 1,
              0,
            ),
          ),
        ),
      );

      expect(fileSystem.clears, 1);
    });

    test('are cleared when the file cannot be read', () async {
      expect((await run(Ok(_Document(bytes: null)))).clears, 1);
    });

    test('a failed cleanup does not fail the pick', () async {
      final fileSystem = _StubFileSystem(
        Ok(_Document()),
        cleared: const Err(FileSystemCleanupFailure('io')),
      );

      final result = await PickFileAttachmentUsecase(
        fileSystem: fileSystem,
        now: () => now,
      ).execute();

      expect((result as Ok).value, hasLength(1));
    });

    test('nothing is cleared when the picker was dismissed', () async {
      expect((await run(const Ok(null))).clears, 0);
    });
  });
}
