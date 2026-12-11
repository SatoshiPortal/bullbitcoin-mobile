/// Display label for a manifest flow id, e.g. `import` becomes `Import`.
String atlasFlowLabel(String flow) {
  if (flow.isEmpty) return flow;
  final words = flow.split('-');
  return [
    for (final word in words)
      if (word.isNotEmpty) '${word[0].toUpperCase()}${word.substring(1)}',
  ].join(' ');
}

/// A count with its noun, singular when the count is one: `1 entry`,
/// `2 entries`.
String atlasCount(int count, String singular, [String? plural]) =>
    '$count ${count == 1 ? singular : plural ?? '${singular}s'}';
