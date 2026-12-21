import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:path/path.dart' as p;

/// UI consistency ratchet gate over production Dart sources under `lib/`,
/// `packages/*/lib/`, and `features/*/lib/`.
///
/// Counts violations per `(rule, relativePath)` (no line numbers):
/// - `tools/ui_consistency_baseline.tsv`: **ceiling-only** allowlist for
///   non-FM files. Increases and unknown keys fail; decreases print a
///   `lower the baseline:` notice without failing so parallel PRs do not
///   conflict on the TSV.
/// - `tools/ui_consistency_fm_deferrals.tsv`: **ceiling-only** allowlist for
///   files modified by active Field Manual PRs. Increases fail; decreases
///   print a notice without failing.
/// - `--compare-ref <git-ref>`: compares both TSVs against `<git-ref>` via
///   `git show` and fails on any new key, any increased allowance, or any key
///   moved from `baseline` into `fm_deferrals`.
///
/// Limits (syntax-only AST via `parseString`, not full type resolution):
/// - Import prefixes (`m.TextFormField()`, `ui.BullButton.big()`) and local
///   top-level homonyms (`class TextFormField {}`, `void showDialog() {}`) are
///   handled, and `controller.showDialog()` / `controller..showDialog()` are
///   ignored unless `controller` is an import prefix for Material/Cupertino.
/// - Local functions or instance methods named `showDialog` called unqualified
///   within a class/block are not scope-resolved and still count.
/// - Re-exports, tear-offs (`final f = showDialog;`), and aliased local types
///   are not resolved across files.
/// - `showSnackBar` matches by method name on any receiver.
/// - `raw-overlay` covers `showDialog` and `showSnackBar` (not
///   `showModalBottomSheet`, `showGeneralDialog`, `showCupertinoDialog`, or
///   `AlertDialog(...)`).
void main(List<String> arguments) {
  String rootPath = '.';
  bool printActual = false;
  String? compareRef;

  for (var i = 0; i < arguments.length; i++) {
    switch (arguments[i]) {
      case '--root':
        if (i + 1 >= arguments.length) {
          stderr.writeln('Usage error: --root requires a path argument.');
          exitCode = 64;
          return;
        }
        rootPath = arguments[++i];
      case '--compare-ref':
        if (i + 1 >= arguments.length) {
          stderr.writeln(
            'Usage error: --compare-ref requires a git ref argument.',
          );
          exitCode = 64;
          return;
        }
        compareRef = arguments[++i];
      case '--print-actual':
        printActual = true;
      default:
        stderr.writeln('Usage error: unknown argument: ${arguments[i]}');
        exitCode = 64;
        return;
    }
  }

  final root = Directory(rootPath).resolveSymbolicLinksSync();
  if (printActual) {
    final scan = scanUiConsistencyWithStats(root);
    for (final entry in _sortedEntries(scan.counts)) {
      stdout.writeln('${entry.key.$1}\t${entry.key.$2}\t${entry.value}');
    }
    return;
  }

  final report = checkUiConsistency(root, compareRef: compareRef);
  for (final notice in report.notices) {
    stdout.writeln(notice);
  }
  for (final error in report.errors) {
    stderr.writeln(error);
  }
  stdout.writeln(
    'UI consistency gate: ${report.fileCount} files, '
    '${report.actualCount} violations (${report.errors.length} gate errors)',
  );
  if (report.errors.isNotEmpty) exitCode = 1;
}

typedef UiRuleKey = (String rule, String path);

class UiConsistencyScanResult {
  final int fileCount;
  final Map<UiRuleKey, int> counts;

  const UiConsistencyScanResult({
    required this.fileCount,
    required this.counts,
  });
}

class UiConsistencyReport {
  final int fileCount;
  final int actualCount;
  final List<String> errors;
  final List<String> notices;

  const UiConsistencyReport({
    required this.fileCount,
    required this.actualCount,
    required this.errors,
    this.notices = const [],
  });
}

UiConsistencyScanResult scanUiConsistencyWithStats(String rootPath) {
  final root = Directory(rootPath).resolveSymbolicLinksSync();
  final files = _productionDartFiles(root);
  final counts = <UiRuleKey, int>{};
  for (final file in files) {
    final relative = file
        .substring(root.length + 1)
        .replaceAll(Platform.pathSeparator, '/');
    final content = File(file).readAsStringSync();
    final parsed = parseString(content: content, throwIfDiagnostics: false);
    final visitor = _UiConsistencyVisitor(relative, parsed.unit);
    parsed.unit.accept(visitor);
    for (final entry in visitor.counts.entries) {
      if (entry.value > 0) {
        counts[(entry.key, relative)] = entry.value;
      }
    }
  }
  return UiConsistencyScanResult(fileCount: files.length, counts: counts);
}

Map<UiRuleKey, int> scanUiConsistency(String rootPath) =>
    scanUiConsistencyWithStats(rootPath).counts;

UiConsistencyReport checkUiConsistency(
  String rootPath, {
  String baselineFile = 'tools/ui_consistency_baseline.tsv',
  String fmDeferralsFile = 'tools/ui_consistency_fm_deferrals.tsv',
  String? compareRef,
}) {
  final root = Directory(rootPath).resolveSymbolicLinksSync();
  final scan = scanUiConsistencyWithStats(root);
  final actual = scan.counts;

  final baseline = _loadTsv('$root/$baselineFile', baselineFile);
  final fmDeferrals = _loadTsv('$root/$fmDeferralsFile', fmDeferralsFile);
  final errors = <String>[];
  final notices = <String>[];

  final overlap = baseline.keys.toSet().intersection(fmDeferrals.keys.toSet());
  for (final key in overlap.toList()..sort(_compareKeys)) {
    errors.add(
      'duplicate-entry: ${key.$1}\t${key.$2} appears in both baseline and fm_deferrals',
    );
  }

  final allKeys = <UiRuleKey>{
    ...actual.keys,
    ...baseline.keys,
    ...fmDeferrals.keys,
  }.toList()..sort(_compareKeys);

  for (final key in allKeys) {
    final count = actual[key] ?? 0;
    final fmCap = fmDeferrals[key];
    if (fmCap != null) {
      if (count > fmCap) {
        errors.add(
          'fm-deferral-exceeded: ${key.$1}\t${key.$2} actual=$count > ceiling=$fmCap',
        );
      } else if (count < fmCap) {
        notices.add('lower the baseline: ${key.$1}\t${key.$2} $fmCap→$count');
      }
      continue;
    }
    final expected = baseline[key] ?? 0;
    if (count > expected) {
      errors.add(
        'new-violation: ${key.$1}\t${key.$2} actual=$count > baseline=$expected',
      );
    } else if (count < expected) {
      notices.add('lower the baseline: ${key.$1}\t${key.$2} $expected→$count');
    }
  }

  if (compareRef != null) {
    final compareResult = _compareAgainstRef(
      root: root,
      compareRef: compareRef,
      baselineFile: baselineFile,
      fmDeferralsFile: fmDeferralsFile,
      currentBaseline: baseline,
      currentFmDeferrals: fmDeferrals,
    );
    errors.addAll(compareResult.errors);
    notices.addAll(compareResult.notices);
  }

  final totalActual = actual.values.fold<int>(0, (a, b) => a + b);
  return UiConsistencyReport(
    fileCount: scan.fileCount,
    actualCount: totalActual,
    errors: errors,
    notices: notices,
  );
}

({List<String> errors, List<String> notices}) _compareAgainstRef({
  required String root,
  required String compareRef,
  required String baselineFile,
  required String fmDeferralsFile,
  required Map<UiRuleKey, int> currentBaseline,
  required Map<UiRuleKey, int> currentFmDeferrals,
}) {
  final verify = Process.runSync('git', [
    '-C',
    root,
    'rev-parse',
    '--verify',
    '$compareRef^{commit}',
  ]);
  if (verify.exitCode != 0) {
    return (
      errors: [
        'compare-ref-error: cannot resolve git ref "$compareRef": ${(verify.stderr as String).trim()}',
      ],
      notices: const [],
    );
  }

  final baseBaseline = _loadTsvFromGitIfPresent(root, compareRef, baselineFile);
  final baseFmDeferrals = _loadTsvFromGitIfPresent(
    root,
    compareRef,
    fmDeferralsFile,
  );
  final errors = <String>[];
  final notices = <String>[];

  if (baseBaseline == null) {
    notices.add(
      'compare-ref: $baselineFile does not exist at $compareRef; skipping baseline ratchet comparison',
    );
  }
  if (baseFmDeferrals == null) {
    notices.add(
      'compare-ref: $fmDeferralsFile does not exist at $compareRef; skipping fm_deferrals ratchet comparison',
    );
  }

  final movedKeys = <UiRuleKey>{};
  if (baseBaseline != null && baseFmDeferrals != null) {
    for (final entry in _sortedEntries(currentFmDeferrals)) {
      final key = entry.key;
      if (baseBaseline.containsKey(key) && !baseFmDeferrals.containsKey(key)) {
        movedKeys.add(key);
        errors.add(
          'ratchet-transfer: ${key.$1}\t${key.$2} moved from baseline into fm_deferrals',
        );
      }
    }
  }

  if (baseBaseline != null) {
    for (final entry in _sortedEntries(currentBaseline)) {
      final key = entry.key;
      final currentVal = entry.value;
      final baseVal = baseBaseline[key];
      if (baseVal == null) {
        errors.add(
          'ratchet-new-key: ${key.$1}\t${key.$2} added to baseline (allowance=$currentVal)',
        );
      } else if (currentVal > baseVal) {
        errors.add(
          'ratchet-increase: ${key.$1}\t${key.$2} baseline increased $baseVal→$currentVal',
        );
      }
    }
  }

  if (baseFmDeferrals != null) {
    for (final entry in _sortedEntries(currentFmDeferrals)) {
      final key = entry.key;
      if (movedKeys.contains(key)) continue;
      final currentVal = entry.value;
      final baseVal = baseFmDeferrals[key];
      if (baseVal == null) {
        errors.add(
          'ratchet-new-key: ${key.$1}\t${key.$2} added to fm_deferrals (allowance=$currentVal)',
        );
      } else if (currentVal > baseVal) {
        errors.add(
          'ratchet-increase: ${key.$1}\t${key.$2} fm_deferrals increased $baseVal→$currentVal',
        );
      }
    }
  }

  return (errors: errors, notices: notices);
}

Map<UiRuleKey, int>? _loadTsvFromGitIfPresent(
  String root,
  String ref,
  String relativePath,
) {
  final lsTree = Process.runSync('git', [
    '-C',
    root,
    'ls-tree',
    '--name-only',
    ref,
    '--',
    relativePath,
  ]);
  if (lsTree.exitCode != 0) {
    throw ProcessException(
      'git',
      ['-C', root, 'ls-tree', '--name-only', ref, '--', relativePath],
      (lsTree.stderr as String).trim(),
      lsTree.exitCode,
    );
  }
  if ((lsTree.stdout as String).trim().isEmpty) {
    return null;
  }
  final res = Process.runSync('git', [
    '-C',
    root,
    'show',
    '$ref:$relativePath',
  ]);
  if (res.exitCode != 0) {
    throw ProcessException(
      'git',
      ['-C', root, 'show', '$ref:$relativePath'],
      (res.stderr as String).trim(),
      res.exitCode,
    );
  }
  return _parseTsv(res.stdout as String, '$ref:$relativePath');
}

List<MapEntry<UiRuleKey, int>> _sortedEntries(Map<UiRuleKey, int> map) {
  final entries = map.entries.toList()
    ..sort((a, b) => _compareKeys(a.key, b.key));
  return entries;
}

int _compareKeys(UiRuleKey a, UiRuleKey b) {
  final ruleCmp = a.$1.compareTo(b.$1);
  if (ruleCmp != 0) return ruleCmp;
  return a.$2.compareTo(b.$2);
}

Map<UiRuleKey, int> _loadTsv(String path, String label) {
  final file = File(path);
  if (!file.existsSync()) return {};
  return _parseTsv(file.readAsStringSync(), label);
}

Map<UiRuleKey, int> _parseTsv(String content, String sourceLabel) {
  final map = <UiRuleKey, int>{};
  final lines = content.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final row = i + 1;
    final rawLine = lines[i].replaceAll('\r', '');
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final parts = line.split('\t');
    if (parts.length != 3) {
      throw FormatException('Invalid TSV line in $sourceLabel:$row: $rawLine');
    }
    final key = (parts[0], parts[1]);
    if (map.containsKey(key)) {
      throw FormatException(
        'Duplicate key in $sourceLabel:$row: ${key.$1}\t${key.$2}',
      );
    }
    final count = int.parse(parts[2]);
    map[key] = count;
  }
  return map;
}

List<String> _productionDartFiles(String root) {
  final roots = <Directory>[Directory('$root/lib')];
  for (final group in ['packages', 'features']) {
    final parent = Directory('$root/$group');
    if (!parent.existsSync()) continue;
    for (final member in parent.listSync(followLinks: false)) {
      if (member is Directory) {
        roots.add(Directory('${member.path}/lib'));
      }
    }
  }
  final generatedSuffix = RegExp(
    r'\.(g|freezed|gr|config|mocks|steps|drift)\.dart$',
  );
  final ignoredDirs = {'generated', 'vendor', 'build', '.dart_tool', 'target'};
  final results = <String>[];
  for (final directory in roots) {
    if (!directory.existsSync()) continue;
    for (final entity in directory.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (generatedSuffix.hasMatch(entity.path)) continue;
      final relative = entity.path
          .substring(root.length + 1)
          .replaceAll(Platform.pathSeparator, '/');
      if (relative.split('/').any(ignoredDirs.contains)) continue;
      results.add(entity.path);
    }
  }
  results.sort();
  return results;
}

String _resolveUri(String relativePath, String rawUri) {
  if (rawUri.startsWith('dart:')) {
    return rawUri;
  }
  if (rawUri.startsWith('package:')) {
    final rest = rawUri.substring('package:'.length);
    final slash = rest.indexOf('/');
    if (slash < 0) return rawUri;
    final pkg = rest.substring(0, slash);
    final inner = p.posix.normalize(rest.substring(slash + 1));
    return 'package:$pkg/$inner';
  }
  final resolved = p.posix.normalize(
    p.posix.join(p.posix.dirname(relativePath), rawUri),
  );
  if (resolved.startsWith('packages/bull_ui/lib/')) {
    return 'package:bull_ui/${resolved.substring('packages/bull_ui/lib/'.length)}';
  }
  return resolved;
}

const _materialPackages = {
  'package:flutter/material.dart',
  'package:flutter/cupertino.dart',
  'package:material_ui/material_ui.dart',
  'package:cupertino_ui/cupertino_ui.dart',
};

class _UiConsistencyVisitor extends RecursiveAstVisitor<void> {
  final String relativePath;
  final Map<String, int> counts = {};
  final Set<String> _localDecls = {};
  final Set<String> _materialPrefixes = {};
  final Set<String> _bullUiPrefixes = {};
  final Set<String> _appThemePrefixes = {};

  _UiConsistencyVisitor(this.relativePath, CompilationUnit unit) {
    for (final decl in unit.declarations) {
      switch (decl) {
        case ClassDeclaration():
          _localDecls.add(decl.namePart.typeName.lexeme);
        case MixinDeclaration():
          _localDecls.add(decl.name.lexeme);
        case EnumDeclaration():
          _localDecls.add(decl.namePart.typeName.lexeme);
        case ExtensionTypeDeclaration():
          _localDecls.add(decl.namePart.typeName.lexeme);
        case FunctionDeclaration():
          _localDecls.add(decl.name.lexeme);
        case TypeAlias():
          _localDecls.add(decl.name.lexeme);
        default:
          break;
      }
    }
    for (final directive in unit.directives) {
      if (directive is ImportDirective) {
        final prefix = directive.prefix?.name;
        if (prefix == null) continue;
        final uris = _directiveUris(directive);
        for (final raw in uris) {
          final resolved = _resolveUri(relativePath, raw);
          if (_materialPackages.contains(resolved)) {
            _materialPrefixes.add(prefix);
          }
          if (resolved.startsWith('package:bull_ui/')) {
            _bullUiPrefixes.add(prefix);
          }
          if (resolved == 'package:bull_ui/app_theme.dart') {
            _appThemePrefixes.add(prefix);
          }
        }
      }
    }
  }

  List<String> _directiveUris(NamespaceDirective node) {
    final uris = <String>[];
    final primary = node.uri.stringValue;
    if (primary != null) uris.add(primary);
    for (final config in node.configurations) {
      final configUri = config.uri.stringValue;
      if (configUri != null) uris.add(configUri);
    }
    return uris;
  }

  void _record(String rule) {
    counts[rule] = (counts[rule] ?? 0) + 1;
  }

  bool get _allowBullUiSrc =>
      relativePath.startsWith('packages/bull_ui/lib/src/') ||
      relativePath == 'packages/bull_ui/lib/bull_ui.dart' ||
      relativePath == 'packages/bull_ui/lib/app_theme.dart' ||
      relativePath == 'packages/bull_ui/lib/pages.dart' ||
      relativePath == 'packages/bull_ui/lib/preview.dart' ||
      relativePath == 'packages/bull_ui/lib/testing.dart';

  bool get _allowAppThemeImport =>
      relativePath.startsWith('lib/') || _allowAppColorsAccess;

  bool get _allowAppColorsAccess =>
      relativePath.startsWith('packages/bull_ui/lib/src/theme/') ||
      relativePath == 'packages/bull_ui/lib/app_theme.dart' ||
      relativePath ==
          'packages/bull_ui/lib/src/payments/bull_action_bar_surface.dart' ||
      relativePath ==
          'packages/bull_ui/lib/src/animations/bull_payment_transition.dart';

  bool get _allowRawOverlay =>
      relativePath.startsWith('packages/bull_ui/lib/src/overlays/') ||
      relativePath.startsWith('packages/bull_ui/lib/src/feedback/');

  bool get _allowLegacyBullButton =>
      relativePath == 'packages/bull_ui/lib/src/buttons/bull_button.dart';

  bool get _allowRawTextFormField =>
      relativePath.startsWith('packages/bull_ui/lib/src/inputs/');

  void _checkDirective(NamespaceDirective node) {
    for (final raw in _directiveUris(node)) {
      final resolved = _resolveUri(relativePath, raw);
      if (!_allowBullUiSrc && resolved.startsWith('package:bull_ui/src/')) {
        _record('bull-ui-src-import');
      }
      if (!_allowAppThemeImport &&
          resolved == 'package:bull_ui/app_theme.dart') {
        _record('app-theme-import');
      }
    }
  }

  @override
  void visitImportDirective(ImportDirective node) {
    _checkDirective(node);
    super.visitImportDirective(node);
  }

  @override
  void visitExportDirective(ExportDirective node) {
    _checkDirective(node);
    super.visitExportDirective(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (!_allowAppColorsAccess) {
      if (node.propertyName.name == 'appColors') {
        _record('app-colors-access');
      } else if (node.realTarget case final PrefixedIdentifier target) {
        if (_appThemePrefixes.contains(target.prefix.name) &&
            target.identifier.name == 'AppColors') {
          _record('app-colors-access');
        }
      }
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (!_allowAppColorsAccess) {
      if (node.identifier.name == 'appColors') {
        _record('app-colors-access');
      } else if (node.prefix.name == 'AppColors' &&
          !_localDecls.contains('AppColors')) {
        _record('app-colors-access');
      }
    }
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    final target = node.realTarget;

    if (!_allowRawOverlay) {
      if (name == 'showSnackBar') {
        _record('raw-overlay');
      } else if (name == 'showDialog') {
        if (target == null && !_localDecls.contains('showDialog')) {
          _record('raw-overlay');
        } else if (target is SimpleIdentifier &&
            _materialPrefixes.contains(target.name)) {
          _record('raw-overlay');
        }
      }
    }

    if (!_allowLegacyBullButton && (name == 'big' || name == 'small')) {
      if (target is SimpleIdentifier &&
          target.name == 'BullButton' &&
          !_localDecls.contains('BullButton')) {
        _record('legacy-bull-button');
      } else if (target is PrefixedIdentifier &&
          _bullUiPrefixes.contains(target.prefix.name) &&
          target.identifier.name == 'BullButton') {
        _record('legacy-bull-button');
      }
    }

    if (!_allowRawTextFormField && name == 'TextFormField') {
      if (target == null && !_localDecls.contains('TextFormField')) {
        _record('raw-text-form-field');
      } else if (target is SimpleIdentifier &&
          _materialPrefixes.contains(target.name)) {
        _record('raw-text-form-field');
      }
    }

    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final namedType = node.constructorName.type;
    final prefix = namedType.importPrefix?.name.lexeme;
    final typeName = namedType.name.lexeme;
    final ctorName = node.constructorName.name?.name;

    if (!_allowLegacyBullButton) {
      final isUnprefixed =
          prefix == null &&
          typeName == 'BullButton' &&
          (ctorName == 'big' || ctorName == 'small') &&
          !_localDecls.contains('BullButton');
      final isPrefixed =
          prefix != null &&
          _bullUiPrefixes.contains(prefix) &&
          typeName == 'BullButton' &&
          (ctorName == 'big' || ctorName == 'small');
      final isParsedAsPrefix =
          prefix == 'BullButton' &&
          ctorName == null &&
          (typeName == 'big' || typeName == 'small') &&
          !_localDecls.contains('BullButton');
      if (isUnprefixed || isPrefixed || isParsedAsPrefix) {
        _record('legacy-bull-button');
      }
    }

    if (!_allowRawTextFormField && typeName == 'TextFormField') {
      final isUnprefixed =
          prefix == null && !_localDecls.contains('TextFormField');
      final isPrefixed = prefix != null && _materialPrefixes.contains(prefix);
      if (isUnprefixed || isPrefixed) {
        _record('raw-text-form-field');
      }
    }

    super.visitInstanceCreationExpression(node);
  }
}
