import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// UI consistency ratchet gate over production Dart sources under `lib/`,
/// `packages/*/lib/`, and `features/*/lib/`.
///
/// Counts violations per `(rule, relativePath)` (no line numbers):
/// - `tools/ui_consistency_baseline.tsv`: **strict ratchet** for non-FM files.
///   Fails if actual > baseline OR actual < baseline (so debt paydowns must
///   lower the baseline in the same PR).
/// - `tools/ui_consistency_fm_deferrals.tsv`: **ceiling-only** allowlist for
///   files modified by active Field Manual PRs. Fails only if actual > ceiling
///   so rebasing FM PRs that clean up entries stays green.
void main(List<String> arguments) {
  String rootPath = '.';
  bool printActual = false;
  for (var i = 0; i < arguments.length; i++) {
    switch (arguments[i]) {
      case '--root':
        rootPath = arguments[++i];
      case '--print-actual':
        printActual = true;
      default:
        stderr.writeln('Unknown argument: ${arguments[i]}');
        exitCode = 2;
        return;
    }
  }

  final root = Directory(rootPath).resolveSymbolicLinksSync();
  if (printActual) {
    final counts = scanUiConsistency(root);
    for (final entry in _sortedEntries(counts)) {
      stdout.writeln('${entry.key.$1}\t${entry.key.$2}\t${entry.value}');
    }
    return;
  }

  final report = checkUiConsistency(root);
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

class UiConsistencyReport {
  final int fileCount;
  final int actualCount;
  final List<String> errors;

  const UiConsistencyReport({
    required this.fileCount,
    required this.actualCount,
    required this.errors,
  });
}

Map<UiRuleKey, int> scanUiConsistency(String rootPath) {
  final root = Directory(rootPath).resolveSymbolicLinksSync();
  final counts = <UiRuleKey, int>{};
  for (final file in _productionDartFiles(root)) {
    final relative = file
        .substring(root.length + 1)
        .replaceAll(Platform.pathSeparator, '/');
    final content = File(file).readAsStringSync();
    final parsed = parseString(content: content, throwIfDiagnostics: false);
    final visitor = _UiConsistencyVisitor(relative);
    parsed.unit.accept(visitor);
    for (final entry in visitor.counts.entries) {
      if (entry.value > 0) {
        counts[(entry.key, relative)] = entry.value;
      }
    }
  }
  return counts;
}

UiConsistencyReport checkUiConsistency(
  String rootPath, {
  String baselineFile = 'tools/ui_consistency_baseline.tsv',
  String fmDeferralsFile = 'tools/ui_consistency_fm_deferrals.tsv',
}) {
  final root = Directory(rootPath).resolveSymbolicLinksSync();
  final files = _productionDartFiles(root);
  final actual = <UiRuleKey, int>{};
  for (final file in files) {
    final relative = file
        .substring(root.length + 1)
        .replaceAll(Platform.pathSeparator, '/');
    final content = File(file).readAsStringSync();
    final parsed = parseString(content: content, throwIfDiagnostics: false);
    final visitor = _UiConsistencyVisitor(relative);
    parsed.unit.accept(visitor);
    for (final entry in visitor.counts.entries) {
      if (entry.value > 0) {
        actual[(entry.key, relative)] = entry.value;
      }
    }
  }

  final baseline = _loadTsv('$root/$baselineFile');
  final fmDeferrals = _loadTsv('$root/$fmDeferralsFile');
  final errors = <String>[];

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
      }
      continue;
    }
    final expected = baseline[key] ?? 0;
    if (count > expected) {
      errors.add(
        'new-violation: ${key.$1}\t${key.$2} actual=$count > baseline=$expected',
      );
    } else if (count < expected) {
      errors.add(
        'stale-baseline: ${key.$1}\t${key.$2} actual=$count < baseline=$expected (lower tools/ui_consistency_baseline.tsv)',
      );
    }
  }

  final totalActual = actual.values.fold<int>(0, (a, b) => a + b);
  return UiConsistencyReport(
    fileCount: files.length,
    actualCount: totalActual,
    errors: errors,
  );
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

Map<UiRuleKey, int> _loadTsv(String path) {
  final file = File(path);
  if (!file.existsSync()) return {};
  final map = <UiRuleKey, int>{};
  for (final rawLine in file.readAsLinesSync()) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final parts = line.split('\t');
    if (parts.length != 3) {
      throw FormatException('Invalid TSV line in $path: $rawLine');
    }
    final count = int.parse(parts[2]);
    map[(parts[0], parts[1])] = count;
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
  return [
    for (final directory in roots)
      if (directory.existsSync())
        for (final entity in directory.listSync(
          recursive: true,
          followLinks: false,
        ))
          if (entity is File &&
              entity.path.endsWith('.dart') &&
              !generatedSuffix.hasMatch(entity.path) &&
              !entity.path
                  .split(Platform.pathSeparator)
                  .any(ignoredDirs.contains))
            entity.path,
  ]..sort();
}

class _UiConsistencyVisitor extends RecursiveAstVisitor<void> {
  final String relativePath;
  final Map<String, int> counts = {};

  _UiConsistencyVisitor(this.relativePath);

  void _record(String rule) {
    counts[rule] = (counts[rule] ?? 0) + 1;
  }

  bool get _allowBullUiSrc =>
      relativePath.startsWith('packages/bull_ui/lib/src/') ||
      relativePath == 'packages/bull_ui/lib/bull_ui.dart' ||
      relativePath == 'packages/bull_ui/lib/preview.dart' ||
      relativePath == 'packages/bull_ui/lib/testing.dart';

  bool get _allowAppColors =>
      relativePath.startsWith('lib/') ||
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

  void _checkDirective(String uri) {
    if (!_allowBullUiSrc && uri.startsWith('package:bull_ui/src/')) {
      _record('bull-ui-src-import');
    }
    if (!_allowAppColors && uri == 'package:bull_ui/app_theme.dart') {
      _record('app-colors-access');
    }
  }

  @override
  void visitImportDirective(ImportDirective node) {
    final uri = node.uri.stringValue;
    if (uri != null) _checkDirective(uri);
    super.visitImportDirective(node);
  }

  @override
  void visitExportDirective(ExportDirective node) {
    final uri = node.uri.stringValue;
    if (uri != null) _checkDirective(uri);
    super.visitExportDirective(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (!_allowAppColors && node.propertyName.name == 'appColors') {
      _record('app-colors-access');
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (!_allowAppColors && node.identifier.name == 'appColors') {
      _record('app-colors-access');
    }
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (!_allowRawOverlay && (name == 'showDialog' || name == 'showSnackBar')) {
      _record('raw-overlay');
    }
    if (!_allowLegacyBullButton &&
        node.target?.toSource() == 'BullButton' &&
        (name == 'big' || name == 'small')) {
      _record('legacy-bull-button');
    }
    if (!_allowRawTextFormField &&
        node.target == null &&
        name == 'TextFormField') {
      _record('raw-text-form-field');
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final namedType = node.constructorName.type;
    final prefix = namedType.importPrefix?.name.lexeme;
    final typeName = namedType.name.lexeme;
    final ctorName = node.constructorName.name?.name;
    final isLegacyBullButton =
        (typeName == 'BullButton' &&
            (ctorName == 'big' || ctorName == 'small')) ||
        (prefix == 'BullButton' &&
            ctorName == null &&
            (typeName == 'big' || typeName == 'small'));
    if (!_allowLegacyBullButton && isLegacyBullButton) {
      _record('legacy-bull-button');
    }
    if (!_allowRawTextFormField && typeName == 'TextFormField') {
      _record('raw-text-form-field');
    }
    super.visitInstanceCreationExpression(node);
  }
}
