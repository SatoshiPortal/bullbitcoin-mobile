import 'package:labels/src/domain/primitive/label_type.dart';

/// One legacy label reduced to the fields the rescue projection may carry.
///
/// The projection is annotations only: origin and spendable/freeze attribution
/// are not part of it, so they are not modelled here at all. The legacy schema
/// keeps them next to the annotation; the rescue never selects them.
final class LegacyLabelAnnotation {
  final LabelType type;
  final String reference;
  final String label;

  const LegacyLabelAnnotation({
    required this.type,
    required this.reference,
    required this.label,
  });

  @override
  bool operator ==(Object other) =>
      other is LegacyLabelAnnotation &&
      other.type == type &&
      other.reference == reference &&
      other.label == label;

  @override
  int get hashCode => Object.hash(type, reference, label);
}
