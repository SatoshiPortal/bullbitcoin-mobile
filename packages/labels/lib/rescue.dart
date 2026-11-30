/// Legacy labels rescue primitives.
///
/// The snapshot is authoritative only together with the rescue authorization
/// the terminal flow composes before opening it. The capture only reads and
/// proves the legacy source: it performs no write, migration, recovery or
/// publication of legacy data, and it produces the annotations-only BIP-329
/// projection the current import path accepts. The verified export writes only
/// the document the user explicitly saves, and proves on a separate user action
/// that the saved document reads back byte for byte.
library;

export 'src/domain/label_failure.dart';
export 'src/domain/legacy_label_annotation.dart';
export 'src/domain/legacy_labels_snapshot.dart';
export 'src/domain/primitive/label_type.dart';
export 'src/public/legacy_labels_rescue.dart';
export 'src/public/verified_legacy_labels_export.dart';
