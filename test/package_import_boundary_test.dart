import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'architecture/workspace_sources.dart';

// A workspace member is reached only through the libraries directly under its
// lib/: the analyzer's implementation_imports lint covers lib/src only, so an
// import of any other nested file (lib/data/..., lib/domain/...) would pass
// unnoticed. No member imports the app.

/// Pre-existing imports of a non-exported file, to fix in their own change.
const _knownExceptions = <String, Set<String>>{
  // The renewal client tests assemble the closed client around the real
  // inventory fixture; the client is deliberately not a public library.
  'test/features/ark/ark_renewal_client_test.dart': {
    'package:bull_ark/src/data/ark_renewal_client.dart',
    'package:bull_ark/src/domain/ark_failure.dart',
    'package:bull_ark/src/domain/repositories/ark_account_registry_repository.dart',
  },
  // Opens the real native wallet in a second isolate; the opener is deliberately not a public library.
  'test/core_test/native/ark_isolate_exit_test.dart': {
    'package:ark/src/data/ark_native_session.dart',
    'package:ark/src/data/scuttle_native_opener.dart',
  },
  // Runs the real background sync of a locked view against the fixture.
  'test/features/sync/public_sync_locked_view_test.dart': {
    'package:background_tasks/src/data/background_wallet_sync_impl.dart',
  },
  // ExternalTorPort is not exported by bull_tor's public libraries.
  'test/core_test/recoverbull/ensure_recoverbull_tor_session_usecase_test.dart':
      {'package:bull_tor/src/domain/ports/external_tor_port.dart'},
  // The default-passphrase device test assembles the RecoverBull vault flow from its internals.
  'integration_test/device/default_passphrase_device_test.dart': {
    'package:bull_recoverbull/src/data/secrets_vault_repository.dart',
    'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart',
    'package:bull_recoverbull/src/domain/usecases/complete_vault_usecase.dart',
    'package:bull_recoverbull/src/domain/usecases/delete_drive_vault_usecase.dart',
    'package:bull_recoverbull/src/domain/usecases/export_drive_vault_usecase.dart',
    'package:bull_recoverbull/src/domain/usecases/list_drive_vaults_usecase.dart',
    'package:bull_recoverbull/src/domain/usecases/manage_backup_settings_usecase.dart',
    'package:bull_recoverbull/src/domain/usecases/pick_vault_usecase.dart',
    'package:bull_recoverbull/src/domain/usecases/read_drive_vault_usecase.dart',
    'package:bull_recoverbull/src/domain/usecases/restore_vault_usecase.dart',
    'package:bull_recoverbull/src/domain/usecases/test_vault_usecase.dart',
    'package:bull_recoverbull/src/presentation/vault_flow_cubit.dart',
    'package:bull_recoverbull/src/presentation/vault_flow_presentation.dart',
    'package:bull_recoverbull/src/views/password_input_view.dart',
    'package:bull_recoverbull/src/recoverbull_flow_navigator.dart',
  },
};

Iterable<String> _sourceUris(String source) => parseString(
  content: source,
  throwIfDiagnostics: false,
).unit.directives.expand(directiveUris);

bool _violatesPagesBoundary(
  String source,
  String text,
  Map<String, String> members,
) {
  final uri = Uri.parse(text);
  final segments = uri.pathSegments;
  final sourceMember = sourceOwner(source, members);
  final String? targetMember;
  if (uri.scheme == 'package' && segments.isNotEmpty) {
    targetMember = segments.first;
  } else if (!uri.hasScheme || uri.scheme == 'file') {
    final target = File(source).absolute.uri.resolveUri(uri).toFilePath();
    targetMember = sourceOwner(p.relative(target), members);
  } else {
    return false;
  }
  if (targetMember == null ||
      !targetMember.endsWith('_pages') ||
      sourceMember == targetMember) {
    return false;
  }
  final sourceRoot = members[sourceMember] ?? '';
  return text != 'package:$targetMember/$targetMember.dart' ||
      (sourceRoot.startsWith('packages/') &&
          !const {
            'packages/atlas',
            'packages/bull_ui_catalogue',
          }.contains(sourceRoot));
}

void main() {
  test('conditional import and export URIs are included', () {
    const source =
        "import 'stub.dart' if (dart.library.io) 'package:bb_mobile/app.dart';\n"
        "export 'package:primitives/primitives.dart' if (dart.library.io) 'package:bb_mobile/init.dart';";
    expect(_sourceUris(source), [
      'stub.dart',
      'package:bb_mobile/app.dart',
      'package:primitives/primitives.dart',
      'package:bb_mobile/init.dart',
    ]);
  });
  test('nested pages are owned separately and never imported by kit tests', () {
    const members = {
      'receive': 'features/receive',
      'receive_pages': 'features/receive/pages',
      'bull_ui': 'packages/bull_ui',
    };
    const source = 'features/receive/pages/lib/src/page.dart';
    expect(sourceOwner(source, members), 'receive_pages');
    expect(
      _violatesPagesBoundary(
        'packages/bull_ui/test/page_test.dart',
        'package:receive_pages/receive_pages.dart',
        members,
      ),
      isTrue,
    );
    expect(
      _violatesPagesBoundary(
        'features/receive/lib/view.dart',
        '../pages/lib/receive_pages.dart',
        members,
      ),
      isTrue,
    );
  });
  test(
    'workspace members are imported only through their public libraries',
    () {
      final members = workspaceMembers();
      expect(members, isNotEmpty);
      final violations = <String>[];
      final manifestByRoot = <String, Map<Object?, Object?>>{};
      final files =
          Process.runSync('git', [
                'ls-files',
                '--cached',
                '--others',
                '--exclude-standard',
                '*.dart',
              ]).stdout
              .toString()
              .split('\n')
              .where((path) => path.isNotEmpty && File(path).existsSync());
      for (final path in files) {
        final owner = sourceOwner(path, members);
        for (final uri in _sourceUris(File(path).readAsStringSync())) {
          if (_violatesPagesBoundary(path, uri, members)) {
            violations.add('$path: $uri');
            continue;
          }
          if (!uri.startsWith('package:')) continue;
          final segments = Uri.parse(uri).pathSegments;
          if (segments.isEmpty) continue;
          final package = segments.first;
          final libraryPath = segments.skip(1).join('/');
          if (package.endsWith('_pages') && package != owner) {
            final root = members[owner] ?? '.';
            final manifest = manifestByRoot.putIfAbsent(
              root,
              () => readPubspec(root),
            );
            final inLibrary = path.startsWith(
              root == '.' ? 'lib/' : '$root/lib/',
            );
            final sections = inLibrary
                ? ['dependencies']
                : ['dependencies', 'dev_dependencies'];
            if (!members.containsKey(package) ||
                !sections.any(
                  (section) =>
                      (manifest[section] as Map?)?.containsKey(package) ??
                      false,
                )) {
              violations.add(
                '$path: $uri must name a direct workspace dependency',
              );
            }
          }
          final crossesMember =
              members.containsKey(package) &&
              package != owner &&
              libraryPath.contains('/');
          final importsApp = owner != null && package == 'bb_mobile';
          if ((crossesMember || importsApp) &&
              !(_knownExceptions[path]?.contains(uri) ?? false)) {
            violations.add('$path: $uri');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    },
  );
}
