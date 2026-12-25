import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'workspace_sources.dart';

const _viewers = {'atlas', 'bull_ui_catalogue'};
const _presentation = {'presentation', 'views', 'widgets'};
const _domainDartLibraries = {
  'dart:async',
  'dart:collection',
  'dart:convert',
  'dart:core',
  'dart:math',
  'dart:typed_data',
};
// Reviewed domain primitives for annotations, time, encoding and validation.
const _domainExternalPackages = {
  'bip21_uri',
  'bip32_keys',
  'bip39_mnemonic',
  'bolt11_decoder',
  'bs58check',
  'clock',
  'convert',
  'crypto',
  'freezed_annotation',
  'meta',
  'path',
  'unorm_dart',
};
const _bindingsPackages = {'rust_bindings', 'onion'};
const _dependencySections = {
  'dependencies',
  'dev_dependencies',
  'dependency_overrides',
};

// Existing violations on 45688053c6, plus pre-existing SDK edges on
// 2ba06c1416. When retiring an edge, remove its exact entry in the same change.
// Do not regenerate this list.
const _legacyViolations = <String>[
  'features/access/lib/src/domain/access_lock_controller.dart: domain-to-sdk -> package:flutter/widgets.dart',
  'features/access/lib/src/domain/access_lock_policy.dart: domain-to-sdk -> package:flutter/widgets.dart',
  'features/backup_metadata/lib/src/domain/usecases/back_up_to_folder_usecase.dart: domain-to-data -> features/backup_metadata/lib/src/data/backup_metadata_repository_impl.dart',
  'features/backup_metadata/lib/src/domain/usecases/restore_from_folder_usecase.dart: domain-to-data -> features/backup_metadata/lib/src/data/backup_metadata_repository_impl.dart',
  'features/backup_metadata/lib/src/views/data_backup_flag_row.dart: presentation-to-data -> features/backup_metadata/lib/src/data/data_backup_availability.dart',
  'features/bull_exchange/lib/src/support_chat/domain/usecases/create_log_attachment_usecase.dart: domain-to-sdk -> package:intl/intl.dart',
  'features/bull_exchange/lib/src/support_chat/domain/usecases/open_support_chat_attachment_usecase.dart: domain-to-sdk -> dart:io',
  'features/bull_exchange/lib/src/support_chat/domain/usecases/open_support_chat_attachment_usecase.dart: domain-to-sdk -> package:path_provider/path_provider.dart',
  'features/bull_exchange/lib/src/support_chat/domain/usecases/open_support_chat_attachment_usecase.dart: domain-to-sdk -> package:share_plus/share_plus.dart',
  'features/bull_exchange/lib/src/support_chat/views/exchange_support_chat_view.dart: presentation-to-data -> features/bull_exchange/lib/src/support_chat/data/attachment_picker_repository_impl.dart',
  'features/network/lib/src/status_check/domain/check_all_service_status_usecase.dart: domain-to-sdk -> dart:io',
  'features/network/lib/src/tor_settings/domain/check_external_tor_connection_usecase.dart: domain-to-sdk -> dart:io',
  'features/network/lib/src/tor_settings/domain/update_tor_proxy_usecase.dart: domain-to-sdk -> dart:io',
  'features/overview/lib/src/domain/overview_detail_controller.dart: domain-to-sdk -> package:flutter/foundation.dart',
  'features/recoverbull/lib/src/domain/usecases/pick_vault_usecase.dart: domain-to-data -> features/recoverbull/lib/src/data/mappers/encrypted_vault_mapper.dart',
  'features/recoverbull/lib/src/domain/usecases/read_folder_vaults_usecase.dart: domain-to-data -> features/recoverbull/lib/src/data/mappers/encrypted_vault_mapper.dart',
  'features/recoverbull/lib/src/domain/usecases/save_vault_usecase.dart: domain-to-data -> features/recoverbull/lib/src/data/mappers/encrypted_vault_mapper.dart',
  'features/wallet_import/lib/src/domain/mnemonic/import_wallet_usecase.dart: domain-to-sdk -> package:synchronized/synchronized.dart',
  'packages/exchange/lib/src/domain/exchange_availability.dart: domain-to-sdk -> dart:io',
  'packages/swaps/lib/src/domain/boltz_swaps.dart: domain-to-sdk -> package:flutter/widgets.dart',
];

bool _isFeature(String? directory) =>
    directory != null && p.split(directory).first == 'features';

bool _isPackage(String? directory) =>
    directory != null && p.split(directory).first == 'packages';

bool _isPagesMember(String? directory) =>
    directory != null && featurePagesPath.hasMatch(directory);

bool _isPresentationPath(List<String> parts, {required bool isPagesMember}) {
  if (isPagesMember) return true;
  final folders = parts.take(parts.length - 1);
  if (folders.any(_presentation.contains)) return true;
  if (folders.isEmpty ||
      folders.contains('domain') ||
      folders.contains('data')) {
    return false;
  }
  final name = parts.last;
  return const ['_view.dart', '_widget.dart', '_page.dart'].any(name.endsWith);
}

String _lib(String directory) => p.normalize(p.join(directory, 'lib'));

String? _readSource(String path) {
  final file = File(path);
  return file.existsSync() ? file.readAsStringSync() : null;
}

Iterable<String> _manifestViolations(
  String owner,
  Map<String, String> members,
  Map<Object?, Object?> manifest,
) sync* {
  final directory = members[owner];
  if (directory == null || _viewers.contains(owner)) return;
  for (final section in _dependencySections) {
    final declarations = manifest[section];
    if (declarations is! Map) continue;
    for (final dependency in declarations.keys.whereType<String>()) {
      if (_viewers.contains(dependency)) {
        yield '$directory/pubspec.yaml: production-to-viewer -> $section:$dependency';
      }
      if (_isPackage(directory) && _isFeature(members[dependency])) {
        yield '$directory/pubspec.yaml: package-to-feature -> $section:$dependency';
      }
    }
  }
}

final class _Boundaries {
  final String app;
  final Map<String, String> members;
  final String? Function(String path) readSource;
  final _concreteRepositories = <String, bool>{};

  _Boundaries(this.app, this.members, {this.readSource = _readSource});

  bool _isConcreteRepository(String path) =>
      _concreteRepositories.putIfAbsent(path, () {
        final content = readSource(path);
        if (content == null) return false;
        final className = p.basenameWithoutExtension(path).replaceAll('_', '');
        final unit = parseString(
          content: content,
          path: path,
          throwIfDiagnostics: false,
        ).unit;
        if (unit.directives.any((directive) => directive is ExportDirective)) {
          return false;
        }
        final classes = unit.declarations.whereType<ClassDeclaration>();
        if (classes.any((declaration) {
          final name = declaration.namePart.typeName.lexeme;
          return !name.startsWith('_') &&
              const ['Datasource', 'Model', 'Mapper'].any(name.endsWith);
        })) {
          return false;
        }
        return classes.any(
          (declaration) =>
              declaration.namePart.typeName.lexeme.toLowerCase() == className &&
              declaration.finalKeyword != null &&
              declaration.abstractKeyword == null &&
              declaration.implementsClause == null,
        );
      });

  String? _targetPath(String source, Uri uri) {
    if (uri.scheme == 'package' && uri.pathSegments.length > 1) {
      final directory = uri.pathSegments.first == app
          ? '.'
          : members[uri.pathSegments.first];
      if (directory == null) return null;
      return p.normalize(
        p.joinAll([_lib(directory), ...uri.pathSegments.skip(1)]),
      );
    }
    if (uri.scheme == 'file') return p.relative(uri.toFilePath());
    if (!uri.hasScheme && !uri.hasAuthority) {
      return p.normalize(p.join(p.dirname(source), uri.toFilePath()));
    }
    return null;
  }

  String? _targetOwner(String? target) {
    if (target == null) return null;
    if (p.isWithin(_lib('.'), target)) return app;
    final owner = sourceOwner(target, members);
    final directory = members[owner];
    return directory != null && p.isWithin(_lib(directory), target)
        ? owner
        : null;
  }

  bool _isDomainSdkEdge(String owner, Uri uri, String? targetOwner) {
    if (_bindingsPackages.contains(targetOwner) && targetOwner != owner) {
      return true;
    }
    return switch (uri.scheme) {
      'dart' => !_domainDartLibraries.contains(uri.toString()),
      'package' =>
        targetOwner == null &&
            !_domainExternalPackages.contains(uri.pathSegments.firstOrNull),
      _ => targetOwner == null,
    };
  }

  Iterable<String> violations(
    String owner,
    String source,
    String content,
  ) sync* {
    final directory = members[owner] ?? '.';
    final sourceParts = p.split(p.relative(source, from: _lib(directory)));
    final name = sourceParts.last;
    final folders = sourceParts.take(sourceParts.length - 1);
    final domain = folders.contains('domain');
    final presentation = _isPresentationPath(
      sourceParts,
      isPagesMember: _isPagesMember(directory),
    );
    final usecase =
        domain &&
        (name.endsWith('_usecase.dart') ||
            sourceParts.indexOf('usecases') ==
                sourceParts.indexOf('domain') + 1);
    final unit = parseString(
      content: content,
      path: source,
      throwIfDiagnostics: false,
    ).unit;
    for (final directive in unit.directives) {
      for (final reference in directiveUris(directive)) {
        final uri = Uri.tryParse(reference);
        if (uri == null) {
          yield '$source: malformed-directive-uri -> $reference';
          continue;
        }
        final target = _targetPath(source, uri);
        final targetOwner = _targetOwner(target);
        if (domain && _isDomainSdkEdge(owner, uri, targetOwner)) {
          yield '$source: domain-to-sdk -> $reference';
        }
        if (target == null || targetOwner == null) continue;
        final targetDirectory = members[targetOwner] ?? '.';
        final targetLib = _lib(targetDirectory);
        if (_isPackage(directory) &&
            !_viewers.contains(owner) &&
            _isFeature(targetDirectory)) {
          yield '$source: package-to-feature -> $target';
        }
        if (!_viewers.contains(owner) && _viewers.contains(targetOwner)) {
          yield '$source: production-to-viewer -> $target';
        }
        if (owner != app && targetOwner == app) {
          yield '$source: member-to-shell -> $target';
        }

        final parts = p.split(p.relative(target, from: targetLib));
        final targetFolders = parts.take(parts.length - 1);
        if (domain &&
            _isPresentationPath(
              parts,
              isPagesMember: _isPagesMember(targetDirectory),
            )) {
          yield '$source: domain-to-presentation -> $target';
        }
        if (!targetFolders.contains('data')) continue;
        if (presentation) yield '$source: presentation-to-data -> $target';
        // Rule #6 allows imports of a repository directly in its data layer,
        // not exports, repository implementations or a subdirectory of data.
        final ownRepositoryImport =
            usecase &&
            directive is ImportDirective &&
            targetOwner == owner &&
            parts[parts.length - 2] == 'data' &&
            !targetFolders.any({'datasources', 'models', 'mappers'}.contains) &&
            parts.last.endsWith('_repository.dart') &&
            _isConcreteRepository(target);
        if (domain && !ownRepositoryImport) {
          yield '$source: domain-to-data -> $target';
        }
      }
    }
  }
}

void main() {
  test('workspace boundaries cannot gain or retain stale legacy edges', () {
    final members = workspaceMembers();
    final app = readPubspec('.')['name'] as String;
    final boundaries = _Boundaries(app, members);
    final violations = <String>{};
    for (final entry in {app: '.', ...members}.entries) {
      if (entry.key != app) {
        violations.addAll(
          _manifestViolations(entry.key, members, readPubspec(entry.value)),
        );
      }
      final lib = Directory(_lib(entry.value));
      if (!lib.existsSync()) continue;
      for (final file
          in lib
              .listSync(recursive: true, followLinks: false)
              .whereType<File>()) {
        if (p.extension(file.path) != '.dart') continue;
        violations.addAll(
          boundaries.violations(entry.key, file.path, file.readAsStringSync()),
        );
      }
    }
    final expected = _legacyViolations.toSet();
    expect(_legacyViolations, expected.toList()..sort());
    final added = violations.difference(expected).toList()..sort();
    final retired = expected.difference(violations).toList()..sort();
    expect(
      [
        for (final edge in added) 'New boundary violation: $edge',
        for (final edge in retired) 'Remove stale entry: $edge',
      ],
      isEmpty,
      reason: [...added, ...retired].join('\n'),
    );
  });

  const members = {
    'owner': 'features/owner',
    'owner_pages': 'features/owner/pages',
    'foo_view': 'features/foo_view',
    'tracker': 'packages/tracker',
    'atlas': 'packages/atlas',
    'bull_ui_catalogue': 'packages/bull_ui_catalogue',
    'primitives': 'packages/primitives',
    'rust_bindings': 'packages/rust_bindings',
    'onion': 'packages/onion',
  };
  const repositoryFixtures = {
    'features/owner/lib/src/data/x_repository.dart':
        'final class XRepository {}',
    'features/owner/lib/src/data/y_repository.dart':
        'abstract interface class YRepository {}',
  };
  final boundaries = _Boundaries(
    'app_shell',
    members,
    readSource: (path) => repositoryFixtures[path],
  );

  test('a use case only imports its own concrete data repository', () {
    const source = 'features/owner/lib/src/domain/read_usecase.dart';
    expect(
      boundaries.violations(
        'owner',
        source,
        "import '../data/x_repository.dart';",
      ),
      isEmpty,
    );
    expect(
      boundaries.violations('owner', source, '''
import '../data/x_datasource.dart';
import '../data/models/x_model.dart';
import '../data/x_repository_impl.dart';
import '../data/datasources/x_repository.dart';
import '../data/mappers/x_repository.dart';
import 'package:tracker/src/data/x_repository.dart';
import '../data/y_repository.dart';
export '../data/x_repository.dart';
'''),
      hasLength(8),
    );
  });

  test('presentation and standalone views cannot reach data', () {
    for (final source in [
      'features/owner/lib/src/presentation/state.dart',
      'features/owner/lib/src/standalone_view.dart',
      'features/owner/lib/src/standalone_widget.dart',
      'features/owner/lib/src/sub/x_view.dart',
    ]) {
      expect(
        boundaries.violations(
          'owner',
          source,
          "import 'package:owner/src/data/x.dart'; "
              "export 'package:tracker/src/data/x.dart';",
        ),
        [contains('presentation-to-data'), contains('presentation-to-data')],
      );
      expect(
        boundaries.violations(
          'owner',
          source,
          "part 'package:owner/src/data/x.dart';",
        ),
        [contains('presentation-to-data')],
      );
    }
  });

  test('the repository exception does not expose other data types', () {
    for (final content in [
      'class XRepository {}',
      'base class XRepository {}',
      'mixin class XRepository {}',
      'abstract final class XRepository {}',
      'sealed class XRepository {}',
      'final class XRepository implements IXRepository {}',
      "export 'x_datasource.dart'; final class XRepository {}",
      for (final suffix in ['Datasource', 'Model', 'Mapper'])
        'final class XRepository {} class X$suffix {}',
    ]) {
      final check = _Boundaries(
        'app_shell',
        members,
        readSource: (_) => content,
      );
      expect(
        check.violations(
          'owner',
          'features/owner/lib/src/domain/read_usecase.dart',
          "import '../data/x_repository.dart';",
        ),
        [contains('domain-to-data')],
        reason: content,
      );
    }
  });

  test('domain distinguishes public capabilities from presentation', () {
    const source = 'features/owner/lib/src/domain/read_usecase.dart';
    expect(
      boundaries.violations(
        'owner',
        source,
        "import 'package:foo_view/foo_view.dart';",
      ),
      isEmpty,
    );
    expect(
      boundaries.violations('owner', source, '''
import 'package:owner_pages/owner_pages.dart';
import '../foo_view.dart';
'''),
      [
        '$source: domain-to-presentation -> features/owner/pages/lib/owner_pages.dart',
        '$source: domain-to-presentation -> features/owner/lib/src/foo_view.dart',
      ],
    );
  });

  test('domain cannot import standalone presentation in any directory', () {
    expect(
      boundaries.violations(
        'owner',
        'features/owner/lib/src/domain/entity.dart',
        '''
import '../standalone_view.dart';
import '../sub/x_widget.dart';
import '../x_page.dart';
''',
      ),
      [for (var i = 0; i < 3; i++) contains('domain-to-presentation')],
    );
  });

  test('malformed directive URIs are reported without aborting the scan', () {
    expect(
      boundaries.violations('tracker', 'packages/tracker/lib/api.dart', '''
import 'http://[';
import 'package:owner/owner.dart';
'''),
      [
        'packages/tracker/lib/api.dart: malformed-directive-uri -> http://[',
        contains('package-to-feature'),
      ],
    );
  });

  test('domain rejects SDK, persistence and presentation imports', () {
    expect(
      boundaries.violations(
        'owner',
        'features/owner/lib/src/domain/entity.dart',
        '''
import 'package:flutter/widgets.dart';
import 'dart:ui';
import 'dart:ffi';
import 'package:drift/drift.dart';
import 'package:sqlite3/sqlite3.dart';
export '../presentation/state.dart';
''',
      ),
      [
        for (var i = 0; i < 5; i++) contains('domain-to-sdk'),
        contains('domain-to-presentation'),
      ],
    );
  });

  test('domain accepts only reviewed SDK and external package libraries', () {
    const source = 'features/owner/lib/src/domain/entity.dart';
    const accepted = [
      'dart:async',
      'dart:typed_data',
      'package:meta/meta.dart',
      'package:primitives/primitives.dart',
      'b.dart',
    ];
    const rejected = [
      'dart:io',
      'dart:isolate',
      'dart:js_interop',
      'package:dio/dio.dart',
      'package:share_plus/share_plus.dart',
      'package:some_plugin/some_plugin.dart',
      'package:rust_bindings/bdk.dart',
      '../../../../../packages/rust_bindings/lib/bdk.dart',
      'package:onion/onion.dart',
      '../../../../../packages/onion/lib/onion.dart',
      'file:///tmp/outside.dart',
      '../../../../../tools/doc_references.dart',
      '../../../tool/local_tool.dart',
    ];
    expect(
      boundaries.violations(
        'owner',
        source,
        [
          for (final uri in accepted) "import '$uri';",
          "part 'entity.freezed.dart';",
        ].join('\n'),
      ),
      isEmpty,
    );
    expect(
      boundaries.violations(
        'owner',
        source,
        [for (final uri in rejected) "import '$uri';"].join('\n'),
      ),
      [for (final uri in rejected) '$source: domain-to-sdk -> $uri'],
    );
  });

  test(
    'checks exports, all conditional alternatives and relative shell edges',
    () {
      expect(
        boundaries.violations('tracker', 'packages/tracker/lib/api.dart', '''
import 'stub.dart' if (dart.library.io) 'package:owner/owner.dart';
export 'stub.dart' if (dart.library.html) 'package:atlas/atlas.dart'
    if (dart.library.io) 'package:bull_ui_catalogue/demo.dart';
part '../../../lib/part.dart';
export 'package:app_shell/app.dart';
'''),
        [
          contains('package-to-feature'),
          contains('production-to-viewer'),
          contains('production-to-viewer'),
          contains('member-to-shell'),
          contains('member-to-shell'),
        ],
      );
    },
  );

  test(
    'viewer dependencies are exempt but package dev dependencies are not',
    () {
      const manifest = {
        'dev_dependencies': {'owner': null},
      };
      expect(_manifestViolations('tracker', members, manifest), [
        'packages/tracker/pubspec.yaml: package-to-feature -> dev_dependencies:owner',
      ]);
      expect(_manifestViolations('atlas', members, manifest), isEmpty);
      expect(
        boundaries.violations(
          'atlas',
          'packages/atlas/lib/api.dart',
          "export 'package:owner/owner.dart';",
        ),
        isEmpty,
      );
    },
  );

  test('visual members belong to features, not to viewers', () {
    for (final section in _dependencySections) {
      final pages = {
        section: {'owner_pages': null},
      };
      final viewers = {
        section: {'atlas': null, 'bull_ui_catalogue': null},
      };
      expect(_manifestViolations('tracker', members, pages), [
        'packages/tracker/pubspec.yaml: package-to-feature -> $section:owner_pages',
      ]);
      expect(_manifestViolations('atlas', members, pages), isEmpty);
      for (final owner in ['owner', 'owner_pages', 'tracker']) {
        expect(_manifestViolations(owner, members, viewers), [
          '${members[owner]}/pubspec.yaml: production-to-viewer -> $section:atlas',
          '${members[owner]}/pubspec.yaml: production-to-viewer -> $section:bull_ui_catalogue',
        ]);
      }
    }

    const directive = "import 'package:owner_pages/src/home_page.dart';";
    expect(
      boundaries.violations(
        'tracker',
        'packages/tracker/lib/api.dart',
        directive,
      ),
      [contains('package-to-feature')],
    );
    expect(
      boundaries.violations('atlas', 'packages/atlas/lib/api.dart', directive),
      isEmpty,
    );
    expect(
      boundaries.violations(
        'owner',
        'features/owner/lib/src/domain/entity.dart',
        "import 'package:owner_pages/pages.dart';",
      ),
      [contains('domain-to-presentation')],
    );
    for (final name in ['home_page.dart', 'page_helpers.dart']) {
      expect(
        boundaries.violations(
          'owner_pages',
          'features/owner/pages/lib/src/$name',
          "import 'package:owner/src/data/x.dart';",
        ),
        [contains('presentation-to-data')],
      );
    }
  });
}
