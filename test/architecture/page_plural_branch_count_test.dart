import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:yaml/yaml.dart';

import 'workspace_sources.dart';

// Approved copy that expresses a number in words or intentionally omits it.
// Locale-specific exceptions must not leak into an unrelated owner catalogue.
const _exemptions =
    <(String catalogue, String key, String? locale, String branch)>{
      ('send_pages', 'coinsSelectedCount', 'ar', 'zero'),
      ('send_pages', 'coinsSelectedCount', 'ar', 'one'),
      ('send_pages', 'coinsSelectedCount', 'ar', 'two'),
      ('coins_pages', 'coinsSummaryCoinsCount', 'ar', 'zero'),
      ('coins_pages', 'coinsSummaryCoinsCount', 'ar', 'one'),
      ('coins_pages', 'coinsSummaryCoinsCount', 'ar', 'two'),
      ('coins_pages', 'coinsUnspentOutputsCount', 'ar', 'zero'),
      ('coins_pages', 'coinsUnspentOutputsCount', 'ar', 'one'),
      ('coins_pages', 'coinsUnspentOutputsCount', 'ar', 'two'),
      ('coins_pages', 'coinsSelectedCount', 'ar', 'zero'),
      ('coins_pages', 'coinsSelectedCount', 'ar', 'one'),
      ('coins_pages', 'coinsSelectedCount', 'ar', 'two'),
      ('coins_pages', 'coinsFreezeConfirmTitle', 'ar', 'zero'),
      ('coins_pages', 'coinsFreezeConfirmTitle', 'ar', 'one'),
      ('coins_pages', 'coinsFreezeConfirmTitle', 'ar', 'two'),
      ('coins_pages', 'coinsFrozenToast', 'ar', 'zero'),
      ('coins_pages', 'coinsFrozenToast', 'ar', 'one'),
      ('coins_pages', 'coinsFrozenToast', 'ar', 'two'),
      ('coins_pages', 'coinsUnfrozenToast', 'ar', 'zero'),
      ('coins_pages', 'coinsUnfrozenToast', 'ar', 'one'),
      ('coins_pages', 'coinsUnfrozenToast', 'ar', 'two'),
      ('coins_pages', 'coinsConfsCount', 'ar', 'zero'),
      ('coins_pages', 'coinsConfsCount', 'ar', 'one'),
      ('coins_pages', 'coinsConfsCount', 'ar', 'two'),
      ('ark_pages', 'vtxosRenewNote', null, '=1'),
      ('ark_pages', 'renewSheetTitle', null, '=1'),
      ('ark_pages', 'renewSheetTitle', null, 'other'),
      ('ark_pages', 'renewSheetDescription', null, '=1'),
      ('ark_pages', 'renewSheetDescription', null, 'other'),
      ('ark_pages', 'arkExitUneconomicalBody', null, '=1'),
      ('ark_pages', 'arkExitUneconomicalBody', null, 'other'),
      ('ark_pages', 'arkExitUneconomicalWorth', null, '=1'),
      ('ark_pages', 'arkExitUneconomicalWorth', null, 'other'),
      ('swap_pages', 'swapRestoreActionable', null, '=0'),
      // Preserve existing singular copy that spells out one or uses a local digit.
      ('exchange_pages', 'exchangeStatisticsTradeCountValue', 'ar', '=1'),
      ('silent_pages', 'silentBlindbitBehindWarning', 'de', '=1'),
      ('swap_pages', 'swapRestoreActionable', 'ar', '=1'),
      ('swap_pages', 'swapRestoreActionable', 'bn', 'one'),
    };

final _plural = RegExp(r'\{(\w+)\s*,\s*plural\s*,');
final _branch = RegExp(r'\s*(=?\w+)\s*\{');

/// gen-l10n validates ICU syntax. Read branch bodies with balanced braces so
/// interpolations and nested expressions do not look like branch boundaries.
Iterable<String> _missingCounts(
  String catalogue,
  String key,
  String locale,
  String message,
) sync* {
  for (final plural in _plural.allMatches(message)) {
    final argument = plural[1] ?? '';
    var cursor = plural.end;
    while (true) {
      final branch = _branch.matchAsPrefix(message, cursor);
      if (branch == null) break;
      final selector = branch[1] ?? '';
      var depth = 1;
      cursor = branch.end;
      while (cursor < message.length && depth != 0) {
        final character = message[cursor++];
        if (character == '{') depth++;
        if (character == '}') depth--;
      }
      if (depth != 0) throw FormatException('Unclosed plural branch', message);
      final body = message.substring(branch.end, cursor - 1);
      if (body.contains('{$argument}') ||
          _exemptions.contains((catalogue, key, locale, selector)) ||
          _exemptions.contains((catalogue, key, null, selector))) {
        continue;
      }
      final exact = selector.startsWith('=')
          ? int.tryParse(selector.substring(1))
          : null;
      if (exact != null) {
        final formats = {
          exact.toString(),
          NumberFormat.decimalPattern(locale).format(exact),
        };
        if (RegExp(
          r'\p{Nd}+',
          unicode: true,
        ).allMatches(body).any((m) => formats.contains(m[0]))) {
          continue;
        }
      }
      yield '$catalogue/$locale/$key: $selector does not show {$argument}';
    }
  }
}

void main() {
  test('pages ARB plural branches render their count', () {
    final errors = <String>[];
    for (final MapEntry(key: catalogue, value: path)
        in workspaceMembers().entries) {
      if (!featurePagesPath.hasMatch(path)) continue;
      final config = File('$path/l10n.yaml');
      if (!config.existsSync()) continue;
      final yaml = loadYaml(config.readAsStringSync()) as YamlMap;
      final dir = Directory('$path/${yaml['arb-dir']}');
      final template = yaml['template-arb-file'] as String;
      final prefix = template.substring(0, template.lastIndexOf('_'));
      for (final file in dir.listSync().whereType<File>()) {
        final basename = file.uri.pathSegments.last;
        if (!basename.startsWith('${prefix}_') || !basename.endsWith('.arb')) {
          continue;
        }
        final messages =
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        final locale = Intl.canonicalizedLocale(
          messages['@@locale'] as String? ??
              basename.substring(prefix.length + 1, basename.length - 4),
        );
        for (final MapEntry(key: key, value: message) in messages.entries) {
          if (!key.startsWith('@') && message is String) {
            errors.addAll(_missingCounts(catalogue, key, locale, message));
          }
        }
      }
    }
    expect(errors, isEmpty, reason: errors.join('\n'));
  });

  test(
    'checks nested and repeated plurals; exemptions stay with their owner',
    () {
      const plural = '{count, plural, =1{1 coin} other{Count: {count}}}';
      expect(_missingCounts('sample_pages', 'coins', 'en', plural), isEmpty);
      expect(
        _missingCounts(
          'sample_pages',
          'coins',
          'en',
          '$plural · {days, plural, one{1 day} other{{days} days}}',
        ),
        ['sample_pages/en/coins: one does not show {days}'],
      );
      const arabic = '{count, plural, one{تم تحديد عنصر واحد} other{{count}}}';
      expect(
        _missingCounts('send_pages', 'coinsSelectedCount', 'ar', arabic),
        isEmpty,
      );
      expect(
        _missingCounts('other_pages', 'coinsSelectedCount', 'ar', arabic),
        hasLength(1),
      );
    },
  );
}
