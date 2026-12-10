/// Display label for a manifest flow id, e.g. `import` becomes `Import`.
String atlasFlowLabel(String flow) {
  if (flow.isEmpty) return flow;
  final words = flow.split('-');
  return [
    for (final word in words)
      if (word.isNotEmpty) '${word[0].toUpperCase()}${word.substring(1)}',
  ].join(' ');
}
