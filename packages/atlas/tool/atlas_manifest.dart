// Loading and comparison of `packages/atlas/manifest.yaml` against the routing
// table scanned by `route_table.dart`.
//
// The manifest is the source of truth for the editor-facing atlas: it groups
// every routing-table entry under a product flow and gives it a stable id,
// title and status. This library only checks that it still describes the code;
// it knows nothing about how a future viewer renders an entry.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'atlas_paths.dart';
import 'route_table.dart';

/// Product flows a manifest entry can belong to, in manifest order.
const atlasFlows = [
  'start',
  'home',
  'receive',
  'send',
  'move',
  'activity',
  'accounts',
  'tools',
  'settings',
  'backup',
  'ark',
  'import',
  'exchange',
  'signers',
  'shell',
];

/// What kind of routing-table entry a record describes.
///
/// - `route`: a `GoRoute` with a builder or pageBuilder.
/// - `redirect_only`: a `GoRoute` that only redirects.
/// - `shell`: a `ShellRoute`, which has no name and no path of its own.
const atlasKinds = ['route', 'shell', 'redirect_only'];

/// How the atlas can present an entry.
const atlasStatuses = ['covered', 'placeholder', 'excluded', 'shell'];

/// One record of `packages/atlas/manifest.yaml`.
final class AtlasManifestEntry {
  const AtlasManifestEntry({
    required this.id,
    required this.flow,
    required this.title,
    required this.kind,
    required this.name,
    required this.path,
    required this.source,
    required this.status,
    this.note,
    this.primaryChild,
  });

  /// Stable slug, unique across the manifest.
  final String id;

  /// One of [atlasFlows].
  final String flow;

  /// Human title, used as the frame caption by a future viewer.
  final String title;

  /// One of [atlasKinds].
  final String kind;

  /// The `name:` argument resolved from the constructor, null when the
  /// constructor declares none (the Ark host routes) and for shells.
  final String? name;

  /// The full path the route is reachable at. Constructors that declare a
  /// relative segment are recorded with their mounted path, so
  /// `/settings/logs` for a constructor that writes `path: 'logs'`.
  final String? path;

  /// `file:line` of the constructor. Matching uses [name] and [path] (or the
  /// shell's file and order); [compareManifestSources] separately fails when
  /// the cited file no longer declares this record's constructor, and reports
  /// a line that has drifted as an advisory warning.
  final String source;

  /// One of [atlasStatuses].
  final String status;

  /// Why an entry is excluded or a placeholder, or what a shell hosts.
  final String? note;

  /// The ID of a representative covered screen hosted by this shell.
  final String? primaryChild;

  @override
  String toString() => '$id ($flow) $kind ${name ?? '-'} ${path ?? '-'}';
}

/// Reads and validates the manifest at [path].
///
/// Throws [AtlasManifestException] when the file is missing or does not follow
/// the documented shape.
AtlasManifest loadAtlasManifest(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    throw AtlasManifestException('$path does not exist');
  }
  final Object? document;
  try {
    document = loadYaml(file.readAsStringSync());
  } on YamlException catch (error) {
    throw AtlasManifestException('$path is not valid YAML: ${error.message}');
  }
  if (document is! YamlMap) {
    throw AtlasManifestException('$path must be a YAML mapping');
  }
  final version = document['version'];
  if (version != 1) {
    throw AtlasManifestException(
      '$path must declare `version: 1`, found ${version ?? 'nothing'}',
    );
  }
  final rawEntries = document['entries'];
  if (rawEntries is! YamlList || rawEntries.isEmpty) {
    throw AtlasManifestException('$path must declare a non-empty `entries:`');
  }
  final entries = <AtlasManifestEntry>[];
  for (final (index, raw) in rawEntries.indexed) {
    if (raw is! YamlMap) {
      throw AtlasManifestException('$path: entries[$index] is not a mapping');
    }
    String required(String key) {
      final value = raw[key];
      if (value is! String || value.trim().isEmpty) {
        throw AtlasManifestException(
          '$path: entries[$index].$key must be a non-empty string',
        );
      }
      return value.trim();
    }

    String? optional(String key) {
      final value = raw[key];
      if (value == null) return null;
      if (value is! String) {
        throw AtlasManifestException(
          '$path: entries[$index].$key must be text',
        );
      }
      return value.trim();
    }

    entries.add(
      AtlasManifestEntry(
        id: required('id'),
        flow: required('flow'),
        title: required('title'),
        kind: required('kind'),
        name: optional('name'),
        path: optional('path'),
        source: required('source'),
        status: required('status'),
        note: optional('note'),
        primaryChild: optional('primaryChild'),
      ),
    );
  }
  return AtlasManifest(entries);
}

/// The parsed manifest.
final class AtlasManifest {
  const AtlasManifest(this.entries);

  final List<AtlasManifestEntry> entries;

  /// The manifest, or the failure description when it cannot be read.
  static AtlasManifest? tryLoad(String path, List<String> problems) {
    try {
      return loadAtlasManifest(path);
    } on AtlasManifestException catch (error) {
      problems.add(error.message);
      return null;
    }
  }
}

/// Thrown when the manifest cannot be read.
final class AtlasManifestException implements Exception {
  AtlasManifestException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Compares the scanned routing table with the manifest in both directions.
///
/// Returns an empty list when they agree, otherwise one actionable sentence per
/// problem. [manifestPath] only shapes the messages.
List<String> compareRouteTable({
  required List<AtlasRouteEntry> routes,
  required AtlasManifest manifest,
  String manifestPath = atlasManifestRelativePath,
}) {
  final problems = <String>[];
  final entries = manifest.entries;

  _checkShape(entries, manifestPath, problems);
  _checkOrder(entries, manifestPath, problems);

  final manifestRoutes = [
    for (final entry in entries)
      if (entry.kind != 'shell') entry,
  ];
  final manifestShells = [
    for (final entry in entries)
      if (entry.kind == 'shell') entry,
  ];

  final actualRoutes = <String, AtlasRouteEntry>{};
  for (final route in routes) {
    if (route.kind == 'shell') continue;
    actualRoutes.putIfAbsent(route.identity, () => route);
  }

  final declared = _DeclaredPaths.of(actualRoutes.values);

  final matched = <String>{};
  final claimed = <String, String>{};
  for (final entry in manifestRoutes) {
    final candidates = <String, AtlasRouteEntry>{};
    final wrongKind = <AtlasRouteEntry>[];
    for (final MapEntry(key: identity, value: route) in actualRoutes.entries) {
      if ((route.name ?? '') != (entry.name ?? '')) continue;
      if (!declared.matches(entry.path, route.path)) continue;
      if (route.kind != entry.kind) {
        wrongKind.add(route);
        continue;
      }
      candidates[identity] = route;
    }
    if (candidates.isEmpty) {
      if (wrongKind.isNotEmpty) {
        problems.add(
          '$manifestPath entry `${entry.id}` declares kind `${entry.kind}`, '
          'but the code has a `${wrongKind.first.kind}` constructor with that '
          'name and path at `${wrongKind.first.source}`. Fix the kind, or the '
          'route.',
        );
        continue;
      }
      problems.add(
        '$manifestPath entry `${entry.id}` '
        '(${_describe(entry.name, entry.path)}) has no routing-table '
        'constructor: the code declares no ${entry.kind} with that name and '
        'path. Remove the entry, or point it at the current route.',
      );
      continue;
    }
    for (final identity in candidates.keys) {
      final owner = claimed[identity];
      if (owner == null) {
        claimed[identity] = entry.id;
        continue;
      }
      problems.add(
        '$manifestPath declares `${entry.id}` and `$owner` for the same '
        'routing-table entry (${_describe(entry.name, entry.path)}): keep one '
        'record, or give each route its own name and path.',
      );
    }
    matched.addAll(candidates.keys);
  }

  for (final MapEntry(key: identity, value: route) in actualRoutes.entries) {
    if (matched.contains(identity)) continue;
    problems.add(
      'routing-table entry without an $manifestPath record: '
      '${_describe(route.name, route.path)} at ${route.source}. '
      'Add it under the flow it belongs to, with a stable id and a title.',
    );
  }

  _compareShells(manifestShells, routes, manifestPath, problems);
  return problems;
}

/// What [compareManifestSources] found.
final class AtlasSourceReport {
  const AtlasSourceReport({required this.problems, required this.warnings});

  /// A `source` that does not designate the record's constructor: the cited
  /// file is gone, or it does not declare that route or shell. The check fails
  /// on any of these.
  final List<String> problems;

  /// Line drift only: the cited file still declares the record's constructor,
  /// at another line. Line numbers are advisory, so these never fail the
  /// check; each one names the constructor's current location.
  final List<String> warnings;
}

/// Checks that every record's `source` still designates what the record
/// describes.
///
/// A record cites the `file:line` of the constructor it describes. The file is
/// what the pointer is checked against: a route is matched to the constructors
/// the scan found in that file by kind, name and normalized path, a shell by
/// its file and its exact line, falling back to the shells no other record
/// claims, in file order, when no shell sits on the cited line. A file that is
/// gone, or that no longer declares the record's constructor, is a problem —
/// that is the code having moved, which the empty-handed loading of a reviewer
/// cannot recover from.
/// A line that has merely shifted is a warning: it sends a reader to the wrong
/// line but names the same file, the comparison matches records by name and
/// path rather than by line, and failing on it would make every unrelated edit
/// above a constructor rewrite the manifest and its generated registry.
///
/// [rootDirectory] defaults to the repository root; [manifestPath] only shapes
/// the messages.
AtlasSourceReport compareManifestSources({
  required List<AtlasRouteEntry> routes,
  required AtlasManifest manifest,
  String manifestPath = atlasManifestRelativePath,
  String? rootDirectory,
}) {
  final problems = <String>[];
  final warnings = <String>[];
  final root = rootDirectory ?? atlasRepositoryRoot;

  final byFile = <String, List<AtlasRouteEntry>>{};
  for (final route in routes) {
    byFile.putIfAbsent(_fileOf(route.source), () => []).add(route);
  }
  final declaredPaths = _DeclaredPaths.of([
    for (final route in routes)
      if (route.kind != 'shell') route,
  ]);
  final shellsByFile = <String, List<AtlasRouteEntry>>{};
  for (final route in routes) {
    if (route.kind != 'shell') continue;
    shellsByFile.putIfAbsent(_fileOf(route.source), () => []).add(route);
  }
  for (final shells in shellsByFile.values) {
    shells.sort((a, b) => _compareSources(a.source, b.source));
  }

  // The constructors that describe [entry], wherever they are.
  List<AtlasRouteEntry> describing(AtlasManifestEntry entry) => [
    for (final route in routes)
      if (route.kind == entry.kind &&
          (route.name ?? '') == (entry.name ?? '') &&
          declaredPaths.matches(entry.path, route.path))
        route,
  ];

  String drift(AtlasManifestEntry entry, String current, String constructor) =>
      '$manifestPath entry `${entry.id}` cites `${entry.source}`, but its '
      '$constructor is now at `$current`. Line numbers are advisory and this '
      'does not fail the check; refresh the source when you next edit the '
      'manifest.';

  // Pair every manifest shell with a scanned shell of its file, one to one. A
  // cited line that holds a shell is direct evidence, so exact matches are
  // resolved first, and only the pointers left over take the unassigned shells
  // in file order. Pairing them all by position would let an earlier record
  // consume the shell a later record cites, leaving two records pointing at the
  // same line while one of them is wrong.
  final shellPairs = <AtlasManifestEntry, AtlasRouteEntry>{};
  final shellEntriesByFile = <String, List<AtlasManifestEntry>>{};
  for (final entry in manifest.entries) {
    if (entry.kind != 'shell') continue;
    shellEntriesByFile.putIfAbsent(_fileOf(entry.source), () => []).add(entry);
  }
  for (final MapEntry(key: file, value: entries)
      in shellEntriesByFile.entries) {
    final shells = shellsByFile[file] ?? const <AtlasRouteEntry>[];
    final assigned = <int>{};
    final pending = <AtlasManifestEntry>[];
    for (final entry in entries) {
      final index = shells.indexWhere((shell) => shell.source == entry.source);
      if (index < 0 || assigned.contains(index)) {
        pending.add(entry);
        continue;
      }
      assigned.add(index);
      shellPairs[entry] = shells[index];
    }
    var previous = -1;
    for (final entry in pending) {
      var index = -1;
      for (
        var candidate = previous + 1;
        candidate < shells.length;
        candidate++
      ) {
        if (assigned.contains(candidate)) continue;
        index = candidate;
        break;
      }
      if (index < 0) continue;
      assigned.add(index);
      previous = index;
      shellPairs[entry] = shells[index];
    }
  }

  for (final entry in manifest.entries) {
    final file = _fileOf(entry.source);
    if (!File(p.join(root, file)).existsSync()) {
      problems.add(
        '$manifestPath entry `${entry.id}` cites `${entry.source}`, whose file '
        'no longer exists. Point it at the file that declares the '
        '${_kindLabel(entry.kind)} now, or remove the entry if the route is '
        'gone.',
      );
      continue;
    }
    if (entry.kind == 'shell') {
      final shell = shellPairs[entry];
      if (shell == null) {
        final shells = shellsByFile[file] ?? const <AtlasRouteEntry>[];
        problems.add(
          '$manifestPath shell entry `${entry.id}` cites `${entry.source}`, '
          'which holds ${shells.length} ShellRoute'
          '${shells.length == 1 ? '' : 's'}, not the one this record '
          'describes: a shell is matched by its file and its line, or by '
          'order of appearance when no other record owns that shell.',
        );
        continue;
      }
      if (shell.source != entry.source) {
        warnings.add(drift(entry, shell.source, 'ShellRoute'));
      }
      continue;
    }
    final here = byFile[file] ?? const <AtlasRouteEntry>[];
    final matches = [
      for (final route in here)
        if (route.kind == entry.kind &&
            (route.name ?? '') == (entry.name ?? '') &&
            declaredPaths.matches(entry.path, route.path))
          route,
    ];
    if (matches.isEmpty) {
      // The cited file declares this name and path under another kind:
      // `compareRouteTable` already reports that precise mismatch, and a second
      // line claiming the file "does not declare this record" would contradict
      // it. A constructor of the right kind in another file is still worth
      // naming, so the suppression only applies when there is nothing to point
      // the reader at.
      final otherKind = here.any(
        (route) =>
            route.kind != entry.kind &&
            (route.name ?? '') == (entry.name ?? '') &&
            declaredPaths.matches(entry.path, route.path),
      );
      final elsewhere = describing(entry);
      if (otherKind && elsewhere.isEmpty) continue;
      final hint = elsewhere.isEmpty
          ? 'The code does not declare ${_describe(entry.name, entry.path)} at '
                'all.'
          : 'It is at '
                '${elsewhere.map((route) => '`${route.source}`').join(', ')}.';
      problems.add(
        '$manifestPath entry `${entry.id}` cites `${entry.source}`, which does '
        'not declare this record (${_describe(entry.name, entry.path)}). '
        '$hint Point the source at that file, or remove the entry if the route '
        'is gone.',
      );
      continue;
    }
    if (matches.any((route) => route.source == entry.source)) continue;
    warnings.add(drift(entry, matches.first.source, _kindLabel(entry.kind)));
  }
  return AtlasSourceReport(problems: problems, warnings: warnings);
}

String _kindLabel(String kind) => switch (kind) {
  'shell' => 'ShellRoute',
  'redirect_only' => 'redirect-only GoRoute',
  _ => 'GoRoute',
};

/// The paths the scanned table declares, in the two shapes it writes them.
///
/// A constructor writes either the full path (`/settings`) or only its own
/// segment (`logs`), which its parent mounts. Comparing a manifest path with a
/// relative constructor therefore means checking the suffix *and* that every
/// prefix above it is mounted somewhere, so a nested route cannot be recorded
/// under a parent that does not exist.
final class _DeclaredPaths {
  const _DeclaredPaths(this.absolute, this.segments);

  factory _DeclaredPaths.of(Iterable<AtlasRouteEntry> routes) {
    final absolute = <String>{};
    final segments = <String>{};
    for (final route in routes) {
      final path = route.path;
      if (path == null || path.isEmpty) continue;
      if (path.startsWith('/')) {
        absolute.add(path);
      } else {
        segments.add(path);
      }
    }
    return _DeclaredPaths(absolute, segments);
  }

  /// Full paths written in the code.
  final Set<String> absolute;

  /// Relative segments written in the code.
  final Set<String> segments;

  /// Whether [manifestPath] records the [declared] constructor path.
  bool matches(String? manifestPath, String? declared) {
    final expected = manifestPath ?? '';
    final segment = declared ?? '';
    if (segment.startsWith('/')) return segment == expected;
    if (!expected.endsWith('/$segment')) return false;
    return _mounted(
      expected.substring(0, expected.length - segment.length - 1),
    );
  }

  /// Whether [path] is a path the table mounts, resolving the chain of
  /// relative segments above it.
  bool _mounted(String path) {
    if (absolute.contains(path)) return true;
    for (final segment in segments) {
      if (!path.endsWith('/$segment')) continue;
      if (_mounted(path.substring(0, path.length - segment.length - 1))) {
        return true;
      }
    }
    return false;
  }
}

String _describe(String? name, String? path) =>
    'name `${name ?? '(none)'}` path `${path ?? '(none)'}`';

void _checkShape(
  List<AtlasManifestEntry> entries,
  String manifestPath,
  List<String> problems,
) {
  final ids = <String>{};
  final entriesById = {for (final entry in entries) entry.id: entry};
  for (final entry in entries) {
    if (!ids.add(entry.id)) {
      problems.add(
        '$manifestPath declares the id `${entry.id}` more than once; ids must '
        'be unique so a viewer and a review can cite one record.',
      );
    }
    if (!atlasFlows.contains(entry.flow)) {
      problems.add(
        '$manifestPath entry `${entry.id}` has flow `${entry.flow}`; use one '
        'of ${atlasFlows.join(', ')}.',
      );
    }
    if (!atlasKinds.contains(entry.kind)) {
      problems.add(
        '$manifestPath entry `${entry.id}` has kind `${entry.kind}`; use one '
        'of ${atlasKinds.join(', ')}.',
      );
    }
    if (!atlasStatuses.contains(entry.status)) {
      problems.add(
        '$manifestPath entry `${entry.id}` has status `${entry.status}`; use '
        'one of ${atlasStatuses.join(', ')}.',
      );
    }
    if (entry.kind == 'shell') {
      if (entry.status != 'shell') {
        problems.add(
          '$manifestPath entry `${entry.id}` is a ShellRoute container; '
          'use `status: shell`, not `${entry.status}`.',
        );
      }
      final child = entriesById[entry.primaryChild];
      if (child == null ||
          child.kind != 'route' ||
          child.status != 'covered' ||
          child.path?.isNotEmpty != true) {
        problems.add(
          '$manifestPath shell entry `${entry.id}` must set `primaryChild` '
          'to the ID of a covered screen with a path.',
        );
      }
    } else {
      if (entry.status == 'shell') {
        problems.add(
          '$manifestPath entry `${entry.id}` is not a ShellRoute container '
          'and cannot use `status: shell`.',
        );
      }
      if (entry.primaryChild != null) {
        problems.add(
          '$manifestPath entry `${entry.id}` cannot set `primaryChild`: '
          'only ShellRoute containers have a representative child.',
        );
      }
    }
    if (entry.kind == 'shell' && (entry.name != null || entry.path != null)) {
      problems.add(
        '$manifestPath entry `${entry.id}` is a shell, so it must leave '
        '`name` and `path` empty: a ShellRoute declares neither.',
      );
    }
    if (entry.kind != 'shell' && entry.path == null) {
      problems.add(
        '$manifestPath entry `${entry.id}` is a `${entry.kind}` without a '
        '`path`; only shells may omit it.',
      );
    }
    if (entry.status == 'excluded') {
      final note = entry.note;
      if (note == null || note.isEmpty) {
        problems.add(
          '$manifestPath entry `${entry.id}` is excluded without a `note`: '
          'say why the atlas cannot present it, so the exclusion can be '
          'revisited.',
        );
      }
    }
  }
}

void _checkOrder(
  List<AtlasManifestEntry> entries,
  String manifestPath,
  List<String> problems,
) {
  // Routes sort by path within their flow; shells have no path, so they sort by
  // their cited source compared as `file:line`, not as text: ordering the raw
  // strings would put `…:111` before `…:99` and make the order this check
  // demands disagree with the file.
  int compare(AtlasManifestEntry a, AtlasManifestEntry b) {
    final byFlow = atlasFlows
        .indexOf(a.flow)
        .compareTo(atlasFlows.indexOf(b.flow));
    if (byFlow != 0) return byFlow;
    final aPath = a.path;
    final bPath = b.path;
    if (aPath == null && bPath == null) {
      return _compareSources(a.source, b.source);
    }
    return (aPath ?? a.source).compareTo(bPath ?? b.source);
  }

  for (var index = 1; index < entries.length; index++) {
    final previous = entries[index - 1];
    final current = entries[index];
    if (compare(previous, current) > 0) {
      problems.add(
        '$manifestPath must be ordered by flow then path, and shells by source '
        'line: `${current.id}` '
        '(${current.flow} ${current.path ?? current.source}) comes after '
        '`${previous.id}` (${previous.flow} '
        '${previous.path ?? previous.source}).',
      );
    }
  }
}

void _compareShells(
  List<AtlasManifestEntry> manifestShells,
  List<AtlasRouteEntry> routes,
  String manifestPath,
  List<String> problems,
) {
  final actual = <String, AtlasRouteEntry>{};
  final ordinals = <String, int>{};
  final shells = [
    for (final route in routes)
      if (route.kind == 'shell') route,
  ]..sort((a, b) => _compareSources(a.source, b.source));
  for (final shell in shells) {
    final file = _fileOf(shell.source);
    final ordinal = ordinals.update(
      file,
      (value) => value + 1,
      ifAbsent: () => 0,
    );
    actual['$file#$ordinal'] = shell;
  }

  final declared = <String, AtlasManifestEntry>{};
  final declaredOrdinals = <String, int>{};
  for (final entry in manifestShells) {
    final file = _fileOf(entry.source);
    final ordinal = declaredOrdinals.update(
      file,
      (value) => value + 1,
      ifAbsent: () => 0,
    );
    declared['$file#$ordinal'] = entry;
  }

  for (final MapEntry(key: key, value: entry) in declared.entries) {
    if (!actual.containsKey(key)) {
      problems.add(
        '$manifestPath shell entry `${entry.id}` (${entry.source}) has no '
        'ShellRoute constructor at that position; the shell flow lists one '
        'entry per ShellRoute in each file, in source order.',
      );
    }
  }
  for (final MapEntry(key: key, value: shell) in actual.entries) {
    if (!declared.containsKey(key)) {
      problems.add(
        'ShellRoute without an $manifestPath record: ${shell.source}. '
        'Add a `kind: shell` entry in the shell flow, in source order.',
      );
    }
  }
}

String _fileOf(String source) {
  final separator = source.lastIndexOf(':');
  return separator < 0 ? source : source.substring(0, separator);
}

/// Orders two `file:line` sources, comparing the line as a number.
///
/// Ordering the raw strings would put `router.dart:9` after `router.dart:10`,
/// which would shift the ordinal used to match shells.
int _compareSources(String a, String b) {
  final byFile = _fileOf(a).compareTo(_fileOf(b));
  if (byFile != 0) return byFile;
  return _lineOf(a).compareTo(_lineOf(b));
}

int _lineOf(String source) {
  final separator = source.lastIndexOf(':');
  if (separator < 0) return 0;
  return int.tryParse(source.substring(separator + 1)) ?? 0;
}
