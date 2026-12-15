import 'dart:io';

import 'package:args/args.dart';
import 'package:bull_docs_site/bull_docs_site.dart';

Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption(
      'repo-root',
      help: 'Path to the repository root.',
      defaultsTo: Directory.current.path,
    )
    ..addOption(
      'out',
      help: 'Output directory for the generated static site.',
      defaultsTo: 'build/docs_site',
    )
    ..addOption(
      'base-path',
      help: 'URL base path for the site (must end with /).',
      defaultsTo: '/bullbitcoin-mobile/',
    )
    ..addOption(
      'sha',
      help: 'Git revision used for all site content (defaults to HEAD).',
    )
    ..addOption(
      'cache-dir',
      help: 'Cache directory for pinned binaries and Mermaid.',
    )
    ..addOption(
      'flutter-bundles',
      help:
          'Directory containing the paired Atlas and Catalogue build artifact.',
    )
    ..addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Print usage information.',
    );

  final ArgResults results;
  try {
    results = parser.parse(arguments);
  } on FormatException catch (e) {
    stderr.writeln('Error: ${e.message}\n');
    stderr.writeln('Usage: docs_site.dart [options]\n${parser.usage}');
    exit(64);
  }

  if (results.flag('help')) {
    stdout.writeln('BULL Developer Documentation Site Builder');
    stdout.writeln('Usage: docs_site.dart [options]\n');
    stdout.writeln(parser.usage);
    return;
  }

  try {
    final repoRoot = results.option('repo-root') ?? Directory.current.path;
    final outDir = results.option('out') ?? 'build/docs_site';
    final basePath = results.option('base-path') ?? '/bullbitcoin-mobile/';
    final summary = await buildDocsSite(
      repoRoot: repoRoot,
      outDir: outDir,
      basePath: basePath,
      sha: results.option('sha'),
      cacheDir: results.option('cache-dir'),
      flutterBundleDir: results.option('flutter-bundles'),
    );
    stdout.writeln(
      'Built BULL docs site at ${summary.outDir} '
      '(base-path=${summary.basePath}, sha=${summary.sha.substring(0, 10)}, '
      'md=${summary.markdownFiles}, images=${summary.stagedImages}, '
      'html=${summary.htmlPages}, github-links=${summary.rewrittenGithubLinks})',
    );
  } on Object catch (e) {
    stderr.writeln('Build failed: $e');
    exit(1);
  }
}
