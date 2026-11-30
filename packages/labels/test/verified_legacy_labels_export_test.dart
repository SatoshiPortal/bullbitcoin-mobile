import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_system/file_system.dart';
import 'package:file_system/testing.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/rescue.dart';
import 'package:labels/src/data/legacy_labels_projection.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

class _Picker extends Mock implements FilePickerPlatform {}

final class _Document extends PlatformFile {
  final Uint8List? bytes;
  final Object? readError;

  _Document({this.bytes, this.readError});

  @override
  String get name => VerifiedLegacyLabelsExport.fileName;

  @override
  Stream<Uint8List> readAsByteStream() async* {
    if (readError case final Object error) throw error;
    yield bytes ?? Uint8List(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A canonical document produced by the real projection path, so the test
/// compares actual BIP-329 bytes rather than a hand-written stand-in.
LegacyLabelsSnapshot snapshotWithRows(int rows) {
  final result = LegacyLabelsProjection.project([
    for (var index = 0; index < rows; index++)
      LegacyLabelAnnotation(
        type: LabelType.address,
        reference: 'placeholder-reference-$index',
        label: 'note $index',
      ),
  ]);
  return (result as Ok<LegacyLabelsSnapshot, LabelFailure>).value;
}

/// The two-step capability the terminal flow drives from its two buttons.
VerifiedLegacyLabelsExport capability(int rows) =>
    VerifiedLegacyLabelsExport(snapshotWithRows(rows));

Matcher _typed<T extends LabelFailure>() =>
    isA<T>().having((failure) => failure.logMessage, 'logMessage', isNull);

void expectOk(Result<void, LabelFailure> result) {
  switch (result) {
    case Ok():
      return;
    case Err(:final failure):
      fail('Expected Ok, got $failure');
  }
}

LabelFailure failureOf(Result<void, LabelFailure> result) {
  switch (result) {
    case Err(:final failure):
      return failure;
    case Ok():
      fail('Expected a failure, got Ok');
  }
}

void main() {
  late _Picker picker;
  late FileSystem fileSystem;
  late Uri savedUri;
  Uint8List? savedBytes;
  String? savedFileName;
  String? savedMimeType;

  setUp(() {
    picker = _Picker();
    fileSystem = openFileSystemForTesting(picker: picker);
    savedUri = Uri.parse(
      'file:///Saved/${VerifiedLegacyLabelsExport.fileName}',
    );
    savedBytes = null;
    savedFileName = null;
    savedMimeType = null;
    registerFallbackValue(FileType.any);
    registerFallbackValue(Uint8List(0));
    when(() => picker.clearTemporaryFiles()).thenAnswer((_) async {});
  });

  void saveReturns(Uri? uri) {
    when(
      () => picker.saveFile(
        fileName: any(named: 'fileName'),
        bytes: any(named: 'bytes'),
        mimeType: any(named: 'mimeType'),
      ),
    ).thenAnswer((invocation) async {
      savedFileName = invocation.namedArguments[#fileName] as String?;
      savedBytes = invocation.namedArguments[#bytes] as Uint8List?;
      savedMimeType = invocation.namedArguments[#mimeType] as String?;
      return uri;
    });
  }

  void saveThrows(Object error) {
    when(
      () => picker.saveFile(
        fileName: any(named: 'fileName'),
        bytes: any(named: 'bytes'),
        mimeType: any(named: 'mimeType'),
      ),
    ).thenThrow(error);
  }

  void pickReturns(PlatformFile? document) {
    when(() => picker.pickFile(type: FileType.any))
        .thenAnswer((_) async => document);
  }

  void pickThrows(Object error) {
    when(() => picker.pickFile(type: FileType.any)).thenThrow(error);
  }

  void clearThrows(Object error) {
    when(() => picker.clearTemporaryFiles()).thenThrow(error);
  }

  void Function() saveCall() =>
      () => picker.saveFile(
        fileName: any(named: 'fileName'),
        bytes: any(named: 'bytes'),
        mimeType: any(named: 'mimeType'),
      );

  void Function() pickCall() =>
      () => picker.pickFile(type: FileType.any);

  void Function() clearCall() =>
      () => picker.clearTemporaryFiles();

  group('zero labels', () {
    test(
      'save and verify are no-op successes without touching the picker',
      () async {
        final export = VerifiedLegacyLabelsExport(
          LegacyLabelsSnapshot(annotations: const [], bytes: Uint8List(0)),
        );

        expect(export.count, 0);
        expect(export.isEmpty, isTrue);
        // A zero-annotation projection needs no document: it is already proof.
        expect(export.isVerified, isTrue);

        expectOk(await export.save(fileSystem));
        expectOk(await export.verify(fileSystem));
        expect(export.isVerified, isTrue);
        verifyZeroInteractions(picker);
      },
    );
  });

  group('the two steps stay separate', () {
    test('a successful save alone does not verify the document', () async {
      final export = capability(1);
      saveReturns(savedUri);

      expectOk(await export.save(fileSystem));

      expect(export.isVerified, isFalse);
      verifyNever(pickCall());
      verifyInOrder([saveCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test('verify before a save is outdated and opens no picker', () async {
      final export = capability(1);

      final failure = failureOf(await export.verify(fileSystem));

      expect(failure, _typed<LegacyLabelsExportOutdatedFailure>());
      expect(export.isVerified, isFalse);
      verifyNever(pickCall());
      verifyNever(saveCall());
      verifyInOrder([clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test('save then verify proves the exact round trip', () async {
      final snapshot = snapshotWithRows(2);
      final export = capability(2);
      saveReturns(savedUri);
      pickReturns(_Document(bytes: snapshot.bytes));

      expectOk(await export.save(fileSystem));
      expect(export.isVerified, isFalse);
      expectOk(await export.verify(fileSystem));
      expect(export.isVerified, isTrue);
      expect(export.count, 2);

      verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test('saves the deterministic name, MIME type and exact bytes', () async {
      final snapshot = snapshotWithRows(1);
      final export = capability(1);
      saveReturns(savedUri);
      pickReturns(_Document(bytes: snapshot.bytes));

      expectOk(await export.save(fileSystem));

      expect(savedFileName, VerifiedLegacyLabelsExport.fileName);
      expect(savedMimeType, VerifiedLegacyLabelsExport.mimeType);
      expect(savedBytes, snapshot.bytes);
      final document = utf8.decode(savedBytes as Uint8List);
      expect(document, contains('"type":"addr"'));
      expect(document, contains('placeholder-reference-0'));

      expectOk(await export.verify(fileSystem));
      verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test(
      'compares against the copy taken when the capability was built',
      () async {
        final snapshot = snapshotWithRows(1);
        final original = Uint8List.fromList(snapshot.bytes);
        final export = VerifiedLegacyLabelsExport(snapshot);
        // A caller that mutates its snapshot cannot change what was saved or
        // what the reselected file is compared against.
        snapshot.bytes[0] ^= 0xFF;
        saveReturns(savedUri);
        pickReturns(_Document(bytes: original));

        expectOk(await export.save(fileSystem));
        expectOk(await export.verify(fileSystem));

        expect(savedBytes, original);
        expect(export.isVerified, isTrue);
        verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
        verifyNoMoreInteractions(picker);
      },
    );

    test('does not report a save before the dialog completes', () async {
      final export = capability(1);
      final saved = Completer<Uri?>();
      when(
        () => picker.saveFile(
          fileName: any(named: 'fileName'),
          bytes: any(named: 'bytes'),
          mimeType: any(named: 'mimeType'),
        ),
      ).thenAnswer((_) => saved.future);

      var settled = false;
      final saving = export.save(fileSystem).then((result) => settled = true);
      await pumpEventQueue();
      expect(settled, isFalse);
      expect(export.isVerified, isFalse);

      saved.complete(savedUri);
      await saving;
      expect(settled, isTrue);
      expect(export.isVerified, isFalse);
      verifyInOrder([saveCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test('does not report verification before the user reselects', () async {
      final snapshot = snapshotWithRows(1);
      final export = capability(1);
      saveReturns(savedUri);
      final picked = Completer<PlatformFile?>();
      when(() => picker.pickFile(type: FileType.any))
          .thenAnswer((_) => picked.future);
      expectOk(await export.save(fileSystem));

      var settled = false;
      final verifying = export
          .verify(fileSystem)
          .then((result) => settled = true);
      await pumpEventQueue();
      expect(settled, isFalse);
      expect(export.isVerified, isFalse);

      picked.complete(_Document(bytes: snapshot.bytes));
      await verifying;
      expect(settled, isTrue);
      expect(export.isVerified, isTrue);
      verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });
  });

  group('save outcomes', () {
    test('a save failure is retryable and never verifies', () async {
      final export = capability(1);
      saveThrows(PlatformException(code: 'save-failed'));

      final failure = failureOf(await export.save(fileSystem));

      expect(failure, _typed<LegacyLabelsExportSaveFailure>());
      expect(export.isVerified, isFalse);
      expect(
        failureOf(await export.verify(fileSystem)),
        _typed<LegacyLabelsExportOutdatedFailure>(),
      );
      verifyNever(pickCall());
      verifyInOrder([saveCall(), clearCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test('a failed save can be retried and then verified', () async {
      final snapshot = snapshotWithRows(1);
      final export = capability(1);
      saveThrows(PlatformException(code: 'save-failed'));
      expect(
        failureOf(await export.save(fileSystem)),
        _typed<LegacyLabelsExportSaveFailure>(),
      );

      saveReturns(savedUri);
      pickReturns(_Document(bytes: snapshot.bytes));
      expectOk(await export.save(fileSystem));
      expect(export.isVerified, isFalse);
      expectOk(await export.verify(fileSystem));
      expect(export.isVerified, isTrue);

      verifyInOrder([
        saveCall(),
        clearCall(),
        saveCall(),
        clearCall(),
        pickCall(),
        clearCall(),
      ]);
      verifyNoMoreInteractions(picker);
    });

    test(
      'a cancelled save is never a success and blocks verification',
      () async {
        final export = capability(1);
        saveReturns(null);

        expect(
          failureOf(await export.save(fileSystem)),
          _typed<LegacyLabelsExportSaveCancelled>(),
        );
        expect(export.isVerified, isFalse);
        expect(
          failureOf(await export.verify(fileSystem)),
          _typed<LegacyLabelsExportOutdatedFailure>(),
        );
        verifyNever(pickCall());
        verifyInOrder([saveCall(), clearCall(), clearCall()]);
        verifyNoMoreInteractions(picker);
      },
    );

    test('a failed new save invalidates an earlier verification', () async {
      final snapshot = snapshotWithRows(1);
      final export = capability(1);
      saveReturns(savedUri);
      pickReturns(_Document(bytes: snapshot.bytes));
      expectOk(await export.save(fileSystem));
      expectOk(await export.verify(fileSystem));
      expect(export.isVerified, isTrue);

      saveReturns(null);
      expect(
        failureOf(await export.save(fileSystem)),
        _typed<LegacyLabelsExportSaveCancelled>(),
      );
      expect(export.isVerified, isFalse);
      expect(
        failureOf(await export.verify(fileSystem)),
        _typed<LegacyLabelsExportOutdatedFailure>(),
      );

      verifyInOrder([
        saveCall(),
        clearCall(),
        pickCall(),
        clearCall(),
        saveCall(),
        clearCall(),
        clearCall(),
      ]);
      verifyNoMoreInteractions(picker);
    });

    test(
      'a successful new save invalidates the previous verification',
      () async {
        final snapshot = snapshotWithRows(1);
        final export = capability(1);
        saveReturns(savedUri);
        pickReturns(_Document(bytes: snapshot.bytes));
        expectOk(await export.save(fileSystem));
        expectOk(await export.verify(fileSystem));
        expect(export.isVerified, isTrue);

        // The same document saved again is a new attempt: the old proof is gone
        // until the user reselects it again.
        expectOk(await export.save(fileSystem));
        expect(export.isVerified, isFalse);
        expectOk(await export.verify(fileSystem));
        expect(export.isVerified, isTrue);

        verifyInOrder([
          saveCall(),
          clearCall(),
          pickCall(),
          clearCall(),
          saveCall(),
          clearCall(),
          pickCall(),
          clearCall(),
        ]);
        verifyNoMoreInteractions(picker);
      },
    );
  });

  group('verify outcomes keep the saved document retryable', () {
    test(
      'a pick failure keeps the saved state so verify can be retried',
      () async {
        final snapshot = snapshotWithRows(1);
        final export = capability(1);
        saveReturns(savedUri);
        pickThrows(PlatformException(code: 'pick-failed'));
        expectOk(await export.save(fileSystem));

        expect(
          failureOf(await export.verify(fileSystem)),
          _typed<LegacyLabelsExportPickFailure>(),
        );
        expect(export.isVerified, isFalse);

        pickReturns(_Document(bytes: snapshot.bytes));
        expectOk(await export.verify(fileSystem));
        expect(export.isVerified, isTrue);
        verifyInOrder([
          saveCall(),
          clearCall(),
          pickCall(),
          clearCall(),
          pickCall(),
          clearCall(),
        ]);
        verifyNoMoreInteractions(picker);
      },
    );

    test(
      'a cancelled pick keeps the saved state so verify can be retried',
      () async {
        final snapshot = snapshotWithRows(1);
        final export = capability(1);
        saveReturns(savedUri);
        pickReturns(null);
        expectOk(await export.save(fileSystem));

        expect(
          failureOf(await export.verify(fileSystem)),
          _typed<LegacyLabelsExportPickCancelled>(),
        );
        expect(export.isVerified, isFalse);

        pickReturns(_Document(bytes: snapshot.bytes));
        expectOk(await export.verify(fileSystem));
        expect(export.isVerified, isTrue);
        verifyInOrder([
          saveCall(),
          clearCall(),
          pickCall(),
          clearCall(),
          pickCall(),
          clearCall(),
        ]);
        verifyNoMoreInteractions(picker);
      },
    );

    test('an unreadable document is retryable', () async {
      final snapshot = snapshotWithRows(1);
      final export = capability(1);
      saveReturns(savedUri);
      pickReturns(_Document(readError: const FormatException('unreadable')));
      expectOk(await export.save(fileSystem));

      expect(
        failureOf(await export.verify(fileSystem)),
        _typed<LegacyLabelsExportReadFailure>(),
      );
      expect(export.isVerified, isFalse);

      pickReturns(_Document(bytes: snapshot.bytes));
      expectOk(await export.verify(fileSystem));
      verifyInOrder([
        saveCall(),
        clearCall(),
        pickCall(),
        clearCall(),
        pickCall(),
        clearCall(),
      ]);
      verifyNoMoreInteractions(picker);
    });

    test('a missing document is retryable', () async {
      final export = capability(1);
      saveReturns(savedUri);
      pickReturns(
        _Document(readError: PathNotFoundException('gone', const OSError())),
      );
      expectOk(await export.save(fileSystem));

      expect(
        failureOf(await export.verify(fileSystem)),
        _typed<LegacyLabelsExportMissingFailure>(),
      );
      expect(export.isVerified, isFalse);
      verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test('a document one byte above the exported size is too large', () async {
      final snapshot = snapshotWithRows(1);
      final export = capability(1);
      final oversized = Uint8List.fromList([...snapshot.bytes, 0x00]);
      saveReturns(savedUri);
      pickReturns(_Document(bytes: oversized));
      expectOk(await export.save(fileSystem));

      final failure = failureOf(await export.verify(fileSystem));

      expect(
        failure,
        isA<LegacyLabelsExportTooLargeFailure>()
            .having(
              (failure) => failure.maxBytes,
              'maxBytes',
              snapshot.bytes.length,
            )
            .having((failure) => failure.logMessage, 'logMessage', isNull),
      );
      expect(export.isVerified, isFalse);
      verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });
  });

  group('byte comparison', () {
    test('an empty reselected file is a mismatch', () async {
      final export = capability(1);
      saveReturns(savedUri);
      pickReturns(_Document(bytes: Uint8List(0)));
      expectOk(await export.save(fileSystem));

      expect(
        failureOf(await export.verify(fileSystem)),
        _typed<LegacyLabelsExportMismatchFailure>(),
      );
      expect(export.isVerified, isFalse);
      verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test('a partial copy is a mismatch', () async {
      final snapshot = snapshotWithRows(1);
      final export = capability(1);
      saveReturns(savedUri);
      pickReturns(
        _Document(bytes: snapshot.bytes.sublist(0, snapshot.bytes.length - 1)),
      );
      expectOk(await export.save(fileSystem));

      expect(
        failureOf(await export.verify(fileSystem)),
        _typed<LegacyLabelsExportMismatchFailure>(),
      );
      expect(export.isVerified, isFalse);
      verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test(
      'a same-length wrong file is a mismatch, then a retry verifies',
      () async {
        final snapshot = snapshotWithRows(1);
        final export = capability(1);
        final wrong = Uint8List.fromList(snapshot.bytes);
        wrong[wrong.length - 1] ^= 0xFF;
        saveReturns(savedUri);
        pickReturns(_Document(bytes: wrong));
        expectOk(await export.save(fileSystem));

        expect(
          failureOf(await export.verify(fileSystem)),
          _typed<LegacyLabelsExportMismatchFailure>(),
        );
        expect(export.isVerified, isFalse);

        // The saved document is still the one to verify: no new save needed.
        pickReturns(_Document(bytes: snapshot.bytes));
        expectOk(await export.verify(fileSystem));
        expect(export.isVerified, isTrue);
        verifyInOrder([
          saveCall(),
          clearCall(),
          pickCall(),
          clearCall(),
          pickCall(),
          clearCall(),
        ]);
        verifyNoMoreInteractions(picker);
      },
    );

    test('reordered rows of the same length are a mismatch', () async {
      final snapshot = snapshotWithRows(2);
      final export = capability(2);
      final lines = utf8.decode(snapshot.bytes).split('\n');
      final reordered = Uint8List.fromList(
        utf8.encode(lines.reversed.join('\n')),
      );
      expect(reordered.length, snapshot.bytes.length);
      saveReturns(savedUri);
      pickReturns(_Document(bytes: reordered));
      expectOk(await export.save(fileSystem));

      expect(
        failureOf(await export.verify(fileSystem)),
        _typed<LegacyLabelsExportMismatchFailure>(),
      );
      expect(export.isVerified, isFalse);
      verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });
  });

  group('a verification can be repeated', () {
    test('a second verify of the same saved document succeeds', () async {
      final snapshot = snapshotWithRows(1);
      final export = capability(1);
      saveReturns(savedUri);
      pickReturns(_Document(bytes: snapshot.bytes));
      expectOk(await export.save(fileSystem));
      expectOk(await export.verify(fileSystem));
      expect(export.isVerified, isTrue);

      expectOk(await export.verify(fileSystem));
      expect(export.isVerified, isTrue);

      verifyInOrder([
        saveCall(),
        clearCall(),
        pickCall(),
        clearCall(),
        pickCall(),
        clearCall(),
      ]);
      verifyNoMoreInteractions(picker);
    });
  });

  group('one step at a time', () {
    test(
      'verify during an unfinished save is refused without a picker',
      () async {
        final snapshot = snapshotWithRows(1);
        final export = capability(1);
        final saved = Completer<Uri?>();
        when(
          () => picker.saveFile(
            fileName: any(named: 'fileName'),
            bytes: any(named: 'bytes'),
            mimeType: any(named: 'mimeType'),
          ),
        ).thenAnswer((_) => saved.future);
        pickReturns(_Document(bytes: snapshot.bytes));

        final saving = export.save(fileSystem);
        await pumpEventQueue();

        expect(
          failureOf(await export.verify(fileSystem)),
          _typed<LegacyLabelsExportBusyFailure>(),
        );
        verifyNever(pickCall());
        expect(export.isVerified, isFalse);

        saved.complete(savedUri);
        expectOk(await saving);
        // Once the save has returned, the separate verify works.
        expectOk(await export.verify(fileSystem));
        expect(export.isVerified, isTrue);

        verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
        verifyNoMoreInteractions(picker);
      },
    );

    test(
      'save during an unfinished verify is refused without a save dialog',
      () async {
        final snapshot = snapshotWithRows(1);
        final export = capability(1);
        saveReturns(savedUri);
        final picked = Completer<PlatformFile?>();
        when(() => picker.pickFile(type: FileType.any))
            .thenAnswer((_) => picked.future);
        expectOk(await export.save(fileSystem));

        final verifying = export.verify(fileSystem);
        await pumpEventQueue();

        expect(
          failureOf(await export.save(fileSystem)),
          _typed<LegacyLabelsExportBusyFailure>(),
        );
        expect(export.isVerified, isFalse);

        picked.complete(_Document(bytes: snapshot.bytes));
        expectOk(await verifying);
        expect(export.isVerified, isTrue);

        // Exactly one save dialog and one reselection happened.
        verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
        verifyNoMoreInteractions(picker);
      },
    );
  });

  group('cleanup never changes an outcome', () {
    test(
      'a cleanup failure does not invalidate an exact verification',
      () async {
        final snapshot = snapshotWithRows(1);
        final export = capability(1);
        saveReturns(savedUri);
        pickReturns(_Document(bytes: snapshot.bytes));
        clearThrows(PlatformException(code: 'cleanup-failed'));

        expectOk(await export.save(fileSystem));
        expectOk(await export.verify(fileSystem));
        expect(export.isVerified, isTrue);

        verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
        verifyNoMoreInteractions(picker);
      },
    );

    test('a cleanup failure does not hide the save category', () async {
      final export = capability(1);
      saveReturns(null);
      clearThrows(PlatformException(code: 'cleanup-failed'));

      expect(
        failureOf(await export.save(fileSystem)),
        _typed<LegacyLabelsExportSaveCancelled>(),
      );
      expect(export.isVerified, isFalse);
      verifyInOrder([saveCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });

    test('a cleanup failure does not hide a mismatch', () async {
      final snapshot = snapshotWithRows(1);
      final export = capability(1);
      final wrong = Uint8List.fromList(snapshot.bytes);
      wrong[wrong.length - 1] ^= 0xFF;
      saveReturns(savedUri);
      pickReturns(_Document(bytes: wrong));
      clearThrows(PlatformException(code: 'cleanup-failed'));
      expectOk(await export.save(fileSystem));

      expect(
        failureOf(await export.verify(fileSystem)),
        _typed<LegacyLabelsExportMismatchFailure>(),
      );
      expect(export.isVerified, isFalse);
      verifyInOrder([saveCall(), clearCall(), pickCall(), clearCall()]);
      verifyNoMoreInteractions(picker);
    });
  });
}
