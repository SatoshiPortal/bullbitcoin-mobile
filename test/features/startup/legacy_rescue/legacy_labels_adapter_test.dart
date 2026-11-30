import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_system/file_system.dart';
import 'package:file_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/rescue.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/testing.dart';

/// The real labels adapter over a scripted capture and the real two-step
/// export capability.
void main() {
  late _Picker picker;
  late FileSystem fileSystem;
  late Uri savedUri;
  late List<Result<LegacyLabelsSnapshot, LabelFailure>> captures;
  late List<String> capturePaths;

  final documents = Directory('/documents');
  final support = Directory('/support');

  setUp(() {
    picker = _Picker();
    fileSystem = openFileSystemForTesting(picker: picker);
    savedUri = Uri.parse(
      'file:///Saved/${VerifiedLegacyLabelsExport.fileName}',
    );
    captures = [];
    capturePaths = [];
    registerFallbackValue(FileType.any);
    registerFallbackValue(Uint8List(0));
    when(() => picker.clearTemporaryFiles()).thenAnswer((_) async {});
  });

  LegacyLabelsAdapter adapter() => LegacyLabelsAdapter(
    documents: documents,
    support: support,
    fileSystem: fileSystem,
    capture:
        ({
          required File legacyDatabase,
          required Directory coordinationDirectory,
          required File modernLabelsDatabase,
        }) async {
          capturePaths.add(
            [
              legacyDatabase.path,
              coordinationDirectory.path,
              modernLabelsDatabase.path,
            ].join('|'),
          );
          return captures.removeAt(0);
        },
  );

  void saveReturns(Uri? uri) {
    when(
      () => picker.saveFile(
        fileName: any(named: 'fileName'),
        bytes: any(named: 'bytes'),
        mimeType: any(named: 'mimeType'),
      ),
    ).thenAnswer((_) async => uri);
  }

  void pickReturns(PlatformFile? document) {
    when(() => picker.pickFile(type: FileType.any))
        .thenAnswer((_) async => document);
  }

  test(
    'captures from the application directories the old install used',
    () async {
      captures.add(Ok(snapshotOf(['note'])));
      await adapter().capture();

      expect(capturePaths, [
        '/documents/bullbitcoin_sqlite.sqlite'
            '|/support/storage-coordination'
            '|/support/databases/labels.sqlite',
      ]);
    },
  );

  test(
    'a first capture starts at revision one and equal bytes keep it',
    () async {
      captures.add(Ok(snapshotOf(['note'])));
      captures.add(Ok(snapshotOf(['note'])));
      final labels = adapter();

      expect(
        _status(await labels.capture()),
        const LegacyLabelsSnapshotStatus(count: 1, revision: 1),
      );
      // A new snapshot object with the same validated bytes is the same
      // revision: the user's file does not go stale on every read.
      expect(
        _status(await labels.capture()),
        const LegacyLabelsSnapshotStatus(count: 1, revision: 1),
      );
    },
  );

  test(
    'a same-count change increments the revision and forces a new save',
    () async {
      captures.add(Ok(snapshotOf(['first'])));
      captures.add(Ok(snapshotOf(['second'])));
      final labels = adapter();
      saveReturns(savedUri);
      pickReturns(_Document(bytes: snapshotOf(['second']).bytes));

      expect(_status(await labels.capture()).revision, 1);
      _ok(await labels.save());
      expect(_status(await labels.capture()).revision, 2);

      // The document the user saved no longer matches the authoritative data.
      expect(
        _failure(await labels.verify()),
        isA<LegacyRescueLabelsOutdatedFailure>(),
      );
      _ok(await labels.save());
      _ok(await labels.verify());
    },
  );

  test(
    'a failed capture keeps the last revision and blocks save and verify',
    () async {
      captures.add(Ok(snapshotOf(['note'])));
      final labels = adapter();
      saveReturns(savedUri);

      expect(_status(await labels.capture()).revision, 1);
      _ok(await labels.save());

      captures.add(Err(const LegacyLabelsBusyFailure()));
      expect(
        _failure(await labels.capture()),
        isA<LegacyRescueLabelsSnapshotUnavailableFailure>(),
      );
      expect(
        _failure(await labels.save()),
        isA<LegacyRescueLabelsSnapshotUnavailableFailure>(),
      );
      expect(
        _failure(await labels.verify()),
        isA<LegacyRescueLabelsSnapshotUnavailableFailure>(),
      );

      // The next success sees the same bytes, so the revision did not move,
      // and it rebuilds the export the failure discarded.
      captures.add(Ok(snapshotOf(['note'])));
      expect(
        _status(await labels.capture()),
        const LegacyLabelsSnapshotStatus(count: 1, revision: 1),
      );
      _ok(await labels.save());
    },
  );

  test('save and verify before any capture are unavailable', () async {
    final labels = adapter();

    expect(
      _failure(await labels.save()),
      isA<LegacyRescueLabelsSnapshotUnavailableFailure>(),
    );
    expect(
      _failure(await labels.verify()),
      isA<LegacyRescueLabelsSnapshotUnavailableFailure>(),
    );
    verifyZeroInteractions(picker);
  });

  test('a dismissed save is never a success', () async {
    captures.add(Ok(snapshotOf(['note'])));
    final labels = adapter();
    saveReturns(null);

    _ok(await labels.capture());
    expect(
      _failure(await labels.save()),
      isA<LegacyRescueLabelsSaveCancelledFailure>(),
    );
    // No save succeeded, so the readback has nothing to prove.
    expect(
      _failure(await labels.verify()),
      isA<LegacyRescueLabelsOutdatedFailure>(),
    );
    verifyNever(() => picker.pickFile(type: FileType.any));
  });

  test('a dismissed readback is retryable', () async {
    final snapshot = snapshotOf(['note']);
    captures.add(Ok(snapshot));
    final labels = adapter();
    saveReturns(savedUri);
    pickReturns(null);

    _ok(await labels.capture());
    _ok(await labels.save());
    expect(
      _failure(await labels.verify()),
      isA<LegacyRescueLabelsVerifyCancelledFailure>(),
    );

    pickReturns(_Document(bytes: snapshot.bytes));
    _ok(await labels.verify());
  });

  test('a wrong, oversized or partial readback is refused', () async {
    final snapshot = snapshotOf(['note']);
    captures.add(Ok(snapshot));
    final labels = adapter();
    saveReturns(savedUri);

    _ok(await labels.capture());
    _ok(await labels.save());

    pickReturns(_Document(bytes: Uint8List(snapshot.bytes.length + 1)));
    expect(
      _failure(await labels.verify()),
      isA<LegacyRescueLabelsWrongFileFailure>(),
    );

    final different = Uint8List.fromList(snapshot.bytes);
    different[0] ^= 0xFF;
    pickReturns(_Document(bytes: different));
    expect(
      _failure(await labels.verify()),
      isA<LegacyRescueLabelsPartialFileFailure>(),
    );

    // A refused readback keeps the saved file, so the same document can be
    // reselected without saving again.
    pickReturns(_Document(bytes: snapshot.bytes));
    _ok(await labels.verify());
  });

  test('an unreadable readback is reported separately', () async {
    final snapshot = snapshotOf(['note']);
    captures.add(Ok(snapshot));
    final labels = adapter();
    saveReturns(savedUri);

    _ok(await labels.capture());
    _ok(await labels.save());

    pickReturns(
      _Document(readError: PathNotFoundException('gone', const OSError())),
    );
    expect(
      _failure(await labels.verify()),
      isA<LegacyRescueLabelsFileUnreadableFailure>(),
    );

    pickReturns(_Document(readError: const FileSystemException('gone')));
    expect(
      _failure(await labels.verify()),
      isA<LegacyRescueLabelsFileUnreadableFailure>(),
    );
  });

  test('a successful empty snapshot is satisfied without a file', () async {
    captures.add(Ok(snapshotOf([])));
    final labels = adapter();

    expect(
      _status(await labels.capture()),
      const LegacyLabelsSnapshotStatus(count: 0, revision: 1),
    );
    _ok(await labels.save());
    _ok(await labels.verify());
    verifyZeroInteractions(picker);
  });
}

LegacyLabelsSnapshot snapshotOf(List<String> labels) {
  return LegacyLabelsSnapshot(
    annotations: [
      for (var index = 0; index < labels.length; index++)
        LegacyLabelAnnotation(
          type: LabelType.address,
          reference: 'reference-$index',
          label: labels[index],
        ),
    ],
    bytes: Uint8List.fromList(
      utf8.encode(
        [
          for (var index = 0; index < labels.length; index++)
            '{"type":"addr","ref":"reference-$index","label":"${labels[index]}"}',
        ].join('\n'),
      ),
    ),
  );
}

LegacyLabelsSnapshotStatus _status(
  Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure> result,
) => result.fold(
  (value) => value,
  (failure) => fail('unexpected failure ${failure.runtimeType}'),
);

void _ok(Result<void, LegacyRescueFailure> result) => result.fold(
  (_) {},
  (failure) => fail('unexpected failure ${failure.runtimeType}'),
);

LegacyRescueFailure _failure(Result<void, LegacyRescueFailure> result) =>
    result.fold((_) => fail('unexpected success'), (failure) => failure);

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
