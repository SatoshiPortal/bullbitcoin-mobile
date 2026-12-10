import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';

/// The manifest entry a phone location resolves to, or null when the manifest
/// declares no route for it.
///
/// A page pushes a real path, which fills the `:parameters` its entry declares,
/// so the comparison works on segments: a literal segment must match exactly, a
/// parameter segment accepts any non-empty value. The most literal match wins,
/// so `/transaction/payjoin/tx/abc` resolves to the payjoin entry rather than to
/// the generic `/transaction/:txId` one.
AtlasEntry? atlasEntryAt(String location) {
  final targets = _segments(location);
  AtlasEntry? best;
  var bestParameters = -1;
  for (final entry in atlasEntries) {
    final path = entry.path;
    if (path == null) continue;
    final pattern = _segments(path);
    if (pattern.length != targets.length) continue;
    var parameters = 0;
    var matches = true;
    for (var i = 0; i < pattern.length; i++) {
      if (pattern[i].startsWith(':')) {
        if (targets[i].isEmpty) {
          matches = false;
          break;
        }
        parameters++;
        continue;
      }
      if (pattern[i] != targets[i]) {
        matches = false;
        break;
      }
    }
    if (!matches) continue;
    if (bestParameters >= 0 && parameters >= bestParameters) continue;
    best = entry;
    bestParameters = parameters;
  }
  return best;
}

List<String> _segments(String path) => [
  for (final segment in path.split('/'))
    if (segment.isNotEmpty) segment,
];
