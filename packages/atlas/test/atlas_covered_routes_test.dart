import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../tool/atlas_manifest.dart';
import '../tool/atlas_paths.dart';

// Two covered routes have no standalone page fixture: their screens need a
// resolved transaction or swap record that only the app can supply, and their
// parent frame links to a path with a fixture id instead of an atlas entry.
// The four detail routes that resolve a stored order, swap order or Payjoin
// session are `excluded` in the manifest instead, because the atlas cannot hand
// them a model at all. Remove an exception once that detail has its own frame.
const _linkedOnly = {'activity-transaction', 'activity-swap'};

void main() {
  final coveredRoutes = loadAtlasManifest(atlasManifestPath).entries
      .where((entry) => entry.kind == 'route' && entry.status == 'covered')
      .map((entry) => entry.id)
      .toSet();
  final framed = atlasPageFrames.keys.toSet();

  test('every covered route has a page frame or an explicit exception', () {
    expect(
      coveredRoutes.difference(framed).difference(_linkedOnly),
      isEmpty,
      reason: 'Add a page frame for each missing covered route.',
    );
  });

  test('link-only exceptions are covered routes without a page frame', () {
    expect(
      _linkedOnly.difference(coveredRoutes),
      isEmpty,
      reason: 'Remove exceptions that are no longer covered manifest routes.',
    );
    expect(
      _linkedOnly.intersection(framed),
      isEmpty,
      reason: 'Remove exceptions that now have a page frame.',
    );
  });

  test('each link-only exception is an AtlasLink.open target', () {
    final pages = Directory(
      p.join(p.dirname(atlasManifestPath), 'lib', 'frames', 'pages'),
    );
    final links = _PageLinks();
    for (final file in pages.listSync().whereType<File>()) {
      if (p.extension(file.path) != '.dart') continue;
      parseString(
        content: file.readAsStringSync(),
        path: file.path,
      ).unit.accept(links);
    }
    expect(
      _linkedOnly.difference(links.targets),
      isEmpty,
      reason: 'Link to each exception by manifest id from a page frame.',
    );
  });
}

final class _PageLinks extends RecursiveAstVisitor<void> {
  final targets = <String>{};

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if ((node.target, node.methodName.name, node.argumentList.arguments) case (
      SimpleIdentifier(name: 'AtlasLink'),
      'open',
      [_, SimpleStringLiteral(:final value), ...],
    )) {
      targets.add(value);
    }
    super.visitMethodInvocation(node);
  }
}
