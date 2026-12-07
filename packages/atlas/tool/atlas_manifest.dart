// Loading and comparison of `packages/atlas/manifest.yaml` against the routing
// table scanned by `route_table.dart`.
//
// The manifest is the source of truth for the editor-facing atlas: it groups
// every routing-table entry under a product flow and gives it a stable id,
// title and status. This library only checks that it still describes the code;
// it knows nothing about how a future viewer renders an entry.
library;

import 'dart:io';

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
const atlasStatuses = ['covered', 'placeholder', 'excluded'];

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

  /// `file:line` of the constructor. Informational: matching uses [name] and
  /// [path] (or the shell's file and order), so a shifted line does not fail
  /// the guard.
  final String source;

  /// One of [atlasStatuses].
  final String status;

  /// Why an entry is excluded or presented as a placeholder.
  final String? note;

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

  final matched = <String>{};
  for (final entry in manifestRoutes) {
    final candidates = <String, AtlasRouteEntry>{};
    for (final MapEntry(key: identity, value: route) in actualRoutes.entries) {
      if ((route.name ?? '') != (entry.name ?? '')) continue;
      if (!_pathMatches(entry.path, route.path)) continue;
      candidates[identity] = route;
    }
    if (candidates.isEmpty) {
      problems.add(
        '$manifestPath entry `${entry.id}` '
        '(${_describe(entry.name, entry.path)}) has no routing-table '
        'constructor: the code declares no GoRoute with that name and path. '
        'Remove the entry, or point it at the current route.',
      );
    } else {
      matched.addAll(candidates.keys);
    }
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

bool _pathMatches(String? manifestPath, String? actualPath) {
  final expected = manifestPath ?? '';
  final declared = actualPath ?? '';
  if (declared.startsWith('/')) return declared == expected;
  // A relative segment is reachable at every parent that mounts it; the
  // manifest records one full path and the constructor only its suffix.
  return expected.endsWith('/$declared');
}

String _describe(String? name, String? path) =>
    'name `${name ?? '(none)'}` path `${path ?? '(none)'}`';

void _checkShape(
  List<AtlasManifestEntry> entries,
  String manifestPath,
  List<String> problems,
) {
  final ids = <String>{};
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
    if (entry.status == 'excluded' &&
        (entry.note == null || entry.note!.isEmpty)) {
      problems.add(
        '$manifestPath entry `${entry.id}` is excluded without a `note`: say '
        'why the atlas cannot present it, so the exclusion can be revisited.',
      );
    }
  }
}

void _checkOrder(
  List<AtlasManifestEntry> entries,
  String manifestPath,
  List<String> problems,
) {
  String sortKey(AtlasManifestEntry entry) =>
      '${atlasFlows.indexOf(entry.flow).toString().padLeft(2, '0')}\u0000'
      '${entry.path ?? entry.source}';
  for (var index = 1; index < entries.length; index++) {
    final previous = entries[index - 1];
    final current = entries[index];
    if (sortKey(previous).compareTo(sortKey(current)) > 0) {
      problems.add(
        '$manifestPath must be ordered by flow then path: `${current.id}` '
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
  ]..sort((a, b) => a.source.compareTo(b.source));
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
