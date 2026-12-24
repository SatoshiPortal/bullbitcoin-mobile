import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'workspace_sources.dart';

// Existing direct uses on develop. Entries and counts may only shrink.
const _legacyReads = <(String, String), int>{
  ('packages/bull_ui/lib/pages/receive/receive_qr_page.dart', 'receiveSwapId'):
      1,
  (
    'packages/bull_ui/lib/pages/receive/receive_qr_page.dart',
    'receiveTransferFee',
  ): 1,
  (
    'packages/bull_ui/lib/pages/receive/receive_qr_page.dart',
    'swapTransferTitle',
  ): 1,
  (
    'packages/bull_ui/lib/pages/send/payment_review_page.dart',
    'sendSlowPaymentWarningDescription',
  ): 1,
  ('packages/bull_ui/lib/pages/send/payment_review_page.dart', 'sendSwapId'): 1,
  (
    'packages/bull_ui/lib/pages/send/payment_review_page.dart',
    'transactionDetailLabelTransferFee',
  ): 1,
  (
    'packages/bull_ui/lib/pages/send/send_payment_issue.dart',
    'bitcoinPriceExchangeRateUnavailable',
  ): 1,
  (
    'packages/bull_ui/lib/pages/send/send_payment_issue.dart',
    'sendErrorAmountAboveMaximum',
  ): 1,
  (
    'packages/bull_ui/lib/pages/send/send_payment_issue.dart',
    'sendErrorAmountBelowMinimum',
  ): 1,
  (
    'packages/bull_ui/lib/pages/send/send_payment_issue.dart',
    'sendErrorAmountBelowSwapLimits',
  ): 1,
  (
    'packages/bull_ui/lib/pages/send/send_payment_issue.dart',
    'sendErrorHardwareWalletCannotSwap',
  ): 1,
  (
    'packages/bull_ui/lib/pages/send/send_payment_issue.dart',
    'sendErrorSwapCreationFailed',
  ): 1,
  (
    'packages/bull_ui/lib/pages/send/send_payment_issue.dart',
    'swapErrorRouteUnavailableGeneric',
  ): 1,
};

class _KitVocabularyReads extends RecursiveAstVisitor<void> {
  final Set<String> overriddenKeys;
  final counts = <String, int>{};

  _KitVocabularyReads(this.overriddenKeys);

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final owner = node.element?.enclosingElement;
    if (overriddenKeys.contains(node.name) &&
        owner?.name == 'BullUiLocalizations' &&
        owner?.library?.uri.toString().startsWith('package:bull_ui/') == true) {
      counts.update(node.name, (value) => value + 1, ifAbsent: () => 1);
    }
    super.visitSimpleIdentifier(node);
  }
}

void main() {
  test('every Novlang manifest path supplies its declared keys', () {
    final manifest = loadYaml(
      File('packages/novlang/manifest.yaml').readAsStringSync(),
    ) as YamlMap;
    final catalogues = (manifest['catalogues'] as YamlMap)
        .cast<String, YamlMap>();
    final templates = <String, Map<String, dynamic>>{};
    final members = workspaceMembers().values.toSet();
    for (final MapEntry(key: id, value: entry) in catalogues.entries) {
      final path = entry['path'] as String;
      expect(
        path == '.' || members.contains(path),
        isTrue,
        reason: '$id: $path',
      );
      if (path.startsWith('features/') && !featurePagesPath.hasMatch(path)) {
        expect(
          File('$path/pages/l10n.yaml').existsSync(),
          isFalse,
          reason: '$id: use the feature catalogue in $path/pages',
        );
      }
      final config =
          loadYaml(File('$path/l10n.yaml').readAsStringSync()) as YamlMap;
      final template = File(
        '$path/${config['arb-dir']}/${config['template-arb-file']}',
      );
      templates[id] =
          jsonDecode(template.readAsStringSync()) as Map<String, dynamic>;
    }
    for (final entry in (manifest['entries'] as YamlList).cast<YamlMap>()) {
      expect(
        templates[entry['catalogue']]?[entry['key']],
        isA<String>(),
        reason: '${entry['catalogue']}/${entry['key']}',
      );
    }
  });

  test('shared pages do not bypass feature Novlang overrides', () async {
    final manifest = loadYaml(
      File('packages/novlang/manifest.yaml').readAsStringSync(),
    ) as YamlMap;
    final overridden = {
      for (final entry in (manifest['entries'] as YamlList).cast<YamlMap>())
        if (entry['catalogue'] != 'bull_ui') entry['key'] as String,
    };
    final roots = [
      'packages/bull_ui/lib/pages',
      for (final path in workspaceMembers().values.where(
        featurePagesPath.hasMatch,
      ))
        '$path/lib',
    ];
    final files = [
      for (final root in roots)
        if (Directory(root).existsSync())
          for (final file in Directory(
            root,
          ).listSync(recursive: true).whereType<File>())
            if (file.path.endsWith('.dart')) file,
    ];
    final repository = Directory.current.absolute.path;
    final config = File('.dart_tool/package_config.json');
    final packages =
        (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List;
    final flutter = packages.cast<Map>().firstWhere(
      (package) => package['name'] == 'flutter',
    );
    final flutterPackage = Directory(
      config.absolute.uri.resolve(flutter['rootUri'] as String).toFilePath(),
    );
    final collection = AnalysisContextCollection(
      includedPaths: [repository],
      sdkPath: p.join(
        flutterPackage.parent.parent.path,
        'bin',
        'cache',
        'dart-sdk',
      ),
    );
    addTearDown(collection.dispose);
    final offenses = <String>[];
    for (final file in files) {
      final text = file.readAsStringSync();
      // An identifier AST node cannot reference a key absent from the source.
      if (!overridden.any(text.contains)) continue;
      final path = file.absolute.path;
      final result = await collection
          .contextFor(path)
          .currentSession
          .getResolvedUnit(path);
      if (result is! ResolvedUnitResult) {
        fail('Could not resolve ${file.path}');
      }
      final reads = _KitVocabularyReads(overridden);
      result.unit.accept(reads);
      for (final MapEntry(key: key, value: count) in reads.counts.entries) {
        if (count > (_legacyReads[(file.path, key)] ?? 0)) {
          offenses.add("('${file.path}', '$key'): $count,");
        }
      }
    }
    expect(
      offenses..sort(),
      isEmpty,
      reason:
          'Use the owner catalogue or pass its resolved copy:\n${offenses.join('\n')}',
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}
