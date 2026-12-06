// Checks that `atlas/manifest.yaml` still describes the app's routing table.
//
// Run from the repository root:
//
//     fvm dart run tools/atlas/check_routes.dart
//
// Exits 0 when the manifest and the code agree, 1 with one actionable line per
// disagreement otherwise. No device, no network, no Flutter engine: it only
// parses sources.
library;

import 'dart:io';

import 'atlas_manifest.dart';
import 'route_table.dart';

void main(List<String> arguments) {
  final manifestPath = _manifestPath(arguments);
  final problems = <String>[];

  List<AtlasRouteEntry> routes;
  try {
    routes = scanRouteTable();
  } on AtlasRouteException catch (error) {
    stderr.writeln('atlas: $error');
    exitCode = 2;
    return;
  }
  final manifest = AtlasManifest.tryLoad(manifestPath, problems);
  if (manifest != null) {
    problems.addAll(
      compareRouteTable(
        routes: routes,
        manifest: manifest,
        manifestPath: manifestPath,
      ),
    );
  }

  if (problems.isEmpty) {
    final shells = routes.where((route) => route.kind == 'shell').length;
    final routeIdentities = {
      for (final route in routes)
        if (route.kind != 'shell') route.identity,
    }.length;
    stdout.writeln(
      'atlas: $manifestPath matches $routeIdentities routes and $shells '
      'shells (${routes.length} constructors, loop-expanded).',
    );
    return;
  }

  stderr.writeln(
    'atlas: ${problems.length} problem(s) between the routing table and '
    '$manifestPath\n',
  );
  for (final problem in problems) {
    stderr.writeln('- $problem');
  }
  stderr.writeln(
    '\nThe routing table is enumerated from every GoRoute/ShellRoute '
    'constructor under lib/ and features/. See atlas/README.md.',
  );
  exitCode = 1;
}

String _manifestPath(List<String> arguments) {
  const defaultPath = 'atlas/manifest.yaml';
  for (var index = 0; index < arguments.length; index++) {
    final argument = arguments[index];
    if (argument == '--manifest' && index + 1 < arguments.length) {
      return arguments[index + 1];
    }
    if (argument.startsWith('--manifest=')) {
      return argument.substring('--manifest='.length);
    }
  }
  return defaultPath;
}
