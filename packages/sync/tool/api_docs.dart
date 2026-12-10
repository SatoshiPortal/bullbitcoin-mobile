import 'dart:io';

import '../../secrets/tool/api_docs.dart'
    show generateApiTrees, updateApiReadme;
import 'native_write_gate.dart' show dartSdkPath;

/// Regenerates the README's call trees from `lib/sync.dart`, `lib/setup.dart`,
/// and `lib/protocol.dart`, with the generator `secrets` uses.
Future<void> main(List<String> arguments) async {
  if (arguments.any((argument) => argument != '--check')) {
    stderr.writeln(
      'Usage: fvm dart packages/sync/tool/api_docs.dart [--check]',
    );
    exitCode = 64;
    return;
  }
  final package = File.fromUri(Platform.script).parent.parent;
  final sdkPath = dartSdkPath(package.path);
  final check = arguments.contains('--check');
  final sections = await Future.wait([
    generateApiTrees(
      libraryPath: '${package.path}/lib/sync.dart',
      sdkPath: sdkPath,
      roots: const ['Sync', 'Wallet', 'WalletLifecycleCapability'],
      failure: 'SyncFailure',
      target: 'sync-api-docs',
    ),
    generateApiTrees(
      libraryPath: '${package.path}/lib/setup.dart',
      sdkPath: sdkPath,
      roots: const [
        'openSync',
        'openBackgroundSync',
        'SyncSetup',
        'BackgroundSync',
        'WalletRevisionDiagnostics',
      ],
      failure: 'SyncFailure',
      target: 'sync-api-docs',
      includeLegend: false,
    ),
    generateApiTrees(
      libraryPath: '${package.path}/lib/protocol.dart',
      sdkPath: sdkPath,
      roots: const ['SyncProtocol', 'WalletRevisionProtocol'],
      failure: 'SyncFailure',
      target: 'sync-api-docs',
      includeLegend: false,
    ),
  ]);
  final current = updateApiReadme(
    File('${package.path}/README.md'),
    sections.join('\n\n'),
    check: check,
    marker: 'sync-api',
  );
  if (check && !current) {
    stderr.writeln('Public API trees are stale. Run make sync-api-docs.');
    exitCode = 1;
    return;
  }
  stdout.writeln(
    current ? 'Public API trees are current.' : 'Updated public API trees.',
  );
}
