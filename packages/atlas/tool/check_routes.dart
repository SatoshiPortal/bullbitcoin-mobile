// Checks that `packages/atlas/manifest.yaml` still describes the app's routing
// table.
//
// Run from the repository root:
//
//     fvm dart packages/atlas/tool/check_routes.dart
//     make atlas-check
//
// Exits 0 when the manifest and the code agree, 1 with one actionable line per
// disagreement otherwise. No device, no network, no Flutter engine: it only
// parses sources.
//
// A `source` whose line has moved but whose file still declares that record is
// printed as a warning and does not fail the check: line numbers are advisory,
// and failing on them would rewrite the manifest and its registry on every
// unrelated edit above a constructor.
library;

import 'dart:io';

import 'atlas_manifest.dart';
import 'atlas_paths.dart';
import 'route_table.dart';

void main() {
  final problems = <String>[];

  List<AtlasRouteEntry> routes;
  try {
    routes = scanRouteTable();
  } on AtlasRouteException catch (error) {
    stderr.writeln('atlas: $error');
    exitCode = 2;
    return;
  }
  final manifest = AtlasManifest.tryLoad(atlasManifestPath, problems);
  var warnings = const <String>[];
  if (manifest != null) {
    problems.addAll(compareRouteTable(routes: routes, manifest: manifest));
    final sources = compareManifestSources(routes: routes, manifest: manifest);
    problems.addAll(sources.problems);
    warnings = sources.warnings;
  }

  for (final warning in warnings) {
    stdout.writeln('atlas warning: $warning');
  }

  if (problems.isEmpty) {
    final shells = routes.where((route) => route.kind == 'shell').length;
    final routeIdentities = {
      for (final route in routes)
        if (route.kind != 'shell') route.identity,
    }.length;
    stdout.writeln(
      'atlas: $atlasManifestRelativePath matches $routeIdentities routes and '
      '$shells shells (${routes.length} constructors, loop-expanded).',
    );
    return;
  }

  stderr.writeln(
    'atlas: ${problems.length} problem(s) between the routing table and '
    '$atlasManifestRelativePath\n',
  );
  for (final problem in problems) {
    stderr.writeln('- $problem');
  }
  stderr.writeln(
    '\nThe routing table is enumerated from every GoRoute/ShellRoute '
    'constructor under the repository root lib/ and features/, and every '
    'manifest `source` must name the file that declares its constructor. See '
    'packages/atlas/README.md.',
  );
  exitCode = 1;
}
