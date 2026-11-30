import 'dart:typed_data';

import 'package:labels/src/domain/legacy_label_annotation.dart';

/// A complete, validated, annotations-only BIP-329 projection of the legacy
/// labels table.
///
/// [bytes] is empty exactly when there is no annotation: an empty projection
/// needs no file. A non-empty projection is the exact UTF-8 document that the
/// current BIP-329 import path reads back to the same ordered tuples.
final class LegacyLabelsSnapshot {
  final List<LegacyLabelAnnotation> annotations;

  /// The encoded BIP-329 JSON Lines document, or empty bytes.
  final Uint8List bytes;

  LegacyLabelsSnapshot({
    required List<LegacyLabelAnnotation> annotations,
    required this.bytes,
  }) : annotations = List.unmodifiable(annotations) {
    if (this.annotations.isEmpty != bytes.isEmpty) {
      throw ArgumentError(
        'An empty projection has no document, and a document has annotations',
      );
    }
  }

  int get count => annotations.length;
  bool get isEmpty => annotations.isEmpty;
}
