import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Ranks titles ahead of secondary terms and breaks ties by visible title.
///
/// Callers supply normalization appropriate to the languages in their catalogue.
List<T> rankTextSearch<T>(
  Iterable<T> entries,
  String query, {
  required String Function(T) title,
  required Iterable<String> Function(T) terms,
  required String Function(String) normalize,
}) {
  final needle = normalize(query);
  if (needle.isEmpty) return [];
  final tokens = needle.split(' ');
  final matches = <({T entry, int score})>[];
  for (final entry in entries) {
    final heading = normalize(title(entry));
    final score = switch (heading) {
      _ when heading == needle => 0,
      _ when heading.startsWith(needle) => 10,
      _ when heading.contains(needle) => 20,
      _ => _termScore(heading, terms(entry).map(normalize), needle, tokens),
    };
    if (score != null) matches.add((entry: entry, score: score));
  }
  matches.sort((a, b) {
    final byScore = a.score.compareTo(b.score);
    return byScore == 0 ? title(a.entry).compareTo(title(b.entry)) : byScore;
  });
  return matches.map((match) => match.entry).toList(growable: false);
}

int? _termScore(
  String title,
  Iterable<String> otherTerms,
  String query,
  List<String> tokens,
) {
  final terms = otherTerms.toList();
  if (terms.contains(query)) return 30;
  if (terms.any((term) => term.startsWith(query))) return 40;
  if (terms.any((term) => term.contains(query))) return 50;
  final searchable = '$title ${terms.join(' ')}';
  return tokens.every(searchable.contains) ? 60 : null;
}

final _combiningMarks = RegExp(r'[\u0300-\u036f]');
final _apostrophes = RegExp('[\u2018\u2019\u02bc\u00b4`]');
final _separators = RegExp(r'[_\-–—]+');
final _whitespace = RegExp(r'\s+');

/// Folds accents, keyboard punctuation and German sharp S for text searches.
///
/// Uses canonical decomposition across scripts. Umlauts fold to their base
/// letter (`ä` to `a`), not to a transliteration (`ae`).
String normalizeSearchText(String value) => unorm
    .nfd(value.toLowerCase())
    .replaceAll(_combiningMarks, '')
    .replaceAll('ß', 'ss')
    .replaceAll(_apostrophes, "'")
    .replaceAll(_separators, ' ')
    .replaceAll(_whitespace, ' ')
    .trim();
