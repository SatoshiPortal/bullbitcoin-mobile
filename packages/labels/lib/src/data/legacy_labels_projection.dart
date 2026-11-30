import 'dart:convert';
import 'dart:typed_data';

import 'package:labels/src/data/bip329_codec.dart';
import 'package:labels/src/data/labels_converter_adapter.dart';
import 'package:labels/src/domain/formatted_labels.dart';
import 'package:labels/src/domain/label_entity.dart';
import 'package:labels/src/domain/labels_import_exception.dart';
import 'package:labels/src/domain/legacy_label_annotation.dart';
import 'package:labels/src/domain/legacy_labels_snapshot.dart';
import 'package:labels/src/domain/label_failure.dart';
import 'package:primitives/primitives.dart';

/// Turns validated legacy annotations into the exact BIP-329 document the
/// current import path can read back, and proves it by re-importing it.
final class LegacyLabelsProjection {
  const LegacyLabelsProjection._();

  static Result<LegacyLabelsSnapshot, LabelFailure> project(
    List<LegacyLabelAnnotation> annotations,
  ) {
    final bounded = List<LegacyLabelAnnotation>.unmodifiable(annotations);
    if (bounded.isEmpty) {
      // A successful empty select is the only no-label state, and it needs no
      // document: the terminal flow skips an empty file.
      return Ok(
        LegacyLabelsSnapshot(annotations: const [], bytes: Uint8List(0)),
      );
    }
    try {
      final codec = Bip329LabelsCodec();
      final entities = [
        for (final annotation in bounded)
          LabelEntity(
            id: 0,
            type: annotation.type,
            label: annotation.label,
            reference: annotation.reference,
          ),
      ];
      final encoded = codec.encode(entities);
      final bytes = Uint8List.fromList(utf8.encode(encoded));
      if (bytes.length > Bip329LabelsCodec.maxImportBytes) {
        return Err(
          const LegacyLabelsBoundsFailure(
            bound: LegacyLabelsBound.document,
            limit: Bip329LabelsCodec.maxImportBytes,
          ),
        );
      }
      // The projection is annotations only: no origin and no spendable field
      // may reach the user's file.
      final lines = const LineSplitter().convert(encoded);
      if (lines.length != bounded.length) {
        return const Err(LegacyLabelsVerificationFailure());
      }
      for (final line in lines) {
        final record = jsonDecode(line);
        if (record is! Map<String, dynamic> ||
            record.length != 3 ||
            !record.containsKey('type') ||
            !record.containsKey('ref') ||
            !record.containsKey('label')) {
          return const Err(LegacyLabelsVerificationFailure());
        }
      }
      // Decode and construct exactly as the real import path does, then
      // compare the ordered tuples. Freezes are a separate channel; this
      // projection must not produce any.
      final decoded = LabelsConverterAdapter(codec)
          .convertFrom(FormattedLabelsBIP329(jsonl: encoded));
      if (decoded.frozen.isNotEmpty ||
          decoded.labels.length != bounded.length) {
        return const Err(LegacyLabelsVerificationFailure());
      }
      for (var index = 0; index < bounded.length; index++) {
        final expected = bounded[index];
        final imported = decoded.labels[index];
        // Compare the decoded annotation itself, before sanitization, so an
        // encoding or decoding change cannot hide behind a normalization the
        // real import would apply later.
        if (imported.type != expected.type ||
            imported.reference != expected.reference ||
            imported.label != expected.label) {
          return const Err(LegacyLabelsVerificationFailure());
        }
        // Then construct exactly what the import stores, which validates the
        // reference as the real path does.
        final stored = LabelEntity(
          id: 0,
          type: imported.type,
          label: imported.label,
          reference: imported.reference,
        );
        if (stored.label != expected.label ||
            stored.reference != expected.reference) {
          return const Err(LegacyLabelsVerificationFailure());
        }
      }
      return Ok(LegacyLabelsSnapshot(annotations: bounded, bytes: bytes));
    } on LabelsImportException {
      return const Err(LegacyLabelsVerificationFailure());
    } on LabelValidationException {
      return const Err(LegacyLabelsNotRepresentableFailure());
    } on FormatException {
      return const Err(LegacyLabelsVerificationFailure());
    } on Exception {
      return const Err(LegacyLabelsUnexpectedFailure());
    }
  }
}
