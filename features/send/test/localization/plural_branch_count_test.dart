// Every plural branch must show the count it was asked for.
//
// `gen-l10n` interpolates `{count}` verbatim inside the branch it selects, and
// the CLDR category names differ per locale: `one` also covers zero in `as`,
// `bn`, `fa`, `fr`, `hi`, `hy` and `pt`, and `few`/`many` cover two to four and
// above five in the Slavic locales. A branch that writes the number as a
// literal therefore shows a wrong count as soon as the category reaches another
// value — `coins_route_view.dart` renders 0 when no coin is selected, and the
// same string is the selection label used for accessibility.
//
// The owner catalogues are tested together with the kit catalogue.

import 'dart:convert';
import 'dart:io';

import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:send_pages/send_pages.dart';
import 'package:silent_pages/silent_pages.dart' show SilentLocalizations;

import 'catalog_paths.dart';

/// Counts covering every CLDR category and plural boundary the catalogs use:
/// zero, singular, the 2–4 `few` range, the 5–20 `many` range, the 21/22
/// boundary where `one` and `few` reappear, and three-digit forms (101, 111)
/// where `many` returns.
const _counts = [0, 1, 2, 3, 5, 11, 21, 22, 101, 111];

/// Plural keys of `bull_ui_en.arb`, bound to the message they render.
final _bullUiMessages = <String, String Function(BullUiLocalizations, int)>{
  'paymentStepsLeft': (l10n, count) => l10n.paymentStepsLeft(count),
};

/// Plural keys of `silent_en.arb`, bound to the message they render.
final _silentMessages = <String, String Function(SilentLocalizations, int)>{
  'silentScanBlocksBehind': (l10n, count) => l10n.silentScanBlocksBehind(count),
  'silentDurationYears': (l10n, count) => l10n.silentDurationYears(count),
  'silentDurationMonths': (l10n, count) => l10n.silentDurationMonths(count),
  'silentDurationWeeks': (l10n, count) => l10n.silentDurationWeeks(count),
  'silentDurationDays': (l10n, count) => l10n.silentDurationDays(count),
  'silentDurationHours': (l10n, count) => l10n.silentDurationHours(count),
};

/// Plural keys of `send_en.arb`, bound to the message they render.
final _sendMessages = <String, String Function(SendLocalizations, int)>{
  'coinsSelectedCount': (l10n, count) => l10n.coinsSelectedCount(count),
};

/// Messages that legitimately carry no number, as `(catalogue, key, locale, count)`.
///
/// A `null` locale exempts every locale for that key and count.
const _exemptions = <(String, String, String?, int)>{
  // The reference English branch is `=0{Complete}`: a finished payment shows
  // its step count as a word, and every locale inherits or translates that.
  ('bull_ui', 'paymentStepsLeft', null, 0),
  // Arabic spells the selected count out ("تم تحديد عنصر واحد") instead of
  // rendering `{count}`; that is an editorial choice, not a formatting gap.
  ('send_pages', 'coinsSelectedCount', 'ar', 0),
  ('send_pages', 'coinsSelectedCount', 'ar', 1),
  ('send_pages', 'coinsSelectedCount', 'ar', 2),
};

final _plural = RegExp(r'\{[^,{}]+,\s*plural\s*,');

Map<String, Object?> _readCatalog(Directory directory, String name) {
  final file = File('${directory.path}/${name}_en.arb');
  if (!file.existsSync()) return const {};
  return (jsonDecode(file.readAsStringSync()) as Map<String, dynamic>)
      .cast<String, Object?>();
}

/// Plural keys declared by the English template of a catalog.
Set<String> _pluralKeys(Directory directory, String name) => {
  for (final entry in _readCatalog(directory, name).entries)
    if (!entry.key.startsWith('@') &&
        entry.value is String &&
        _plural.hasMatch(entry.value as String))
      entry.key,
};

/// The count in the digits the locale writes numbers with.
String _formatted(int count, String localeName) =>
    NumberFormat.decimalPattern(localeName).format(count);

Iterable<String> _digitRuns(String text) => RegExp(
  r'\p{Nd}+',
  unicode: true,
).allMatches(text).map((match) => match.group(0) ?? '');

bool _isExempt(String catalogue, String key, String localeName, int count) =>
    _exemptions.any(
      (exemption) =>
          exemption.$1 == catalogue &&
          exemption.$2 == key &&
          (exemption.$3 == null || exemption.$3 == localeName) &&
          exemption.$4 == count,
    );

void _expectCount({
  required String catalogue,
  required Locale locale,
  required Map<String, String Function(int)> messages,
}) {
  final localeName = Intl.canonicalizedLocale(locale.toString());
  final violations = <String>[];
  for (final entry in messages.entries) {
    for (final count in _counts) {
      if (_isExempt(catalogue, entry.key, localeName, count)) continue;
      final text = entry.value(count);
      final expected = {count.toString(), _formatted(count, localeName)};
      if (_digitRuns(text).any(expected.contains)) continue;
      violations.add(
        '${entry.key}($count) renders "$text", which carries no number equal '
        'to $count (${expected.join(' or ')}); a plural branch that shows the '
        'count must render it from {count} instead of a literal, because the '
        'same branch covers other counts',
      );
    }
  }
  expect(violations, isEmpty, reason: '$localeName plural branches:');
}

void main() {
  final bullUiDirectory = catalogueDirectory('packages/bull_ui');
  final sendDirectory = catalogueDirectory('features/send');
  final silentDirectory = catalogueDirectory('features/silent');

  test('every bull_ui plural key is rendered here', () {
    expect(
      _pluralKeys(bullUiDirectory, 'bull_ui'),
      _bullUiMessages.keys.toSet(),
    );
  });

  test('every send plural key is rendered here', () {
    expect(_pluralKeys(sendDirectory, 'send'), _sendMessages.keys.toSet());
  });

  for (final locale in BullUiLocalizations.supportedLocales) {
    test('bull_ui $locale renders the count in every plural branch', () async {
      final l10n = await BullUiLocalizations.delegate.load(locale);
      _expectCount(
        catalogue: 'bull_ui',
        locale: locale,
        messages: {
          for (final entry in _bullUiMessages.entries)
            entry.key: (count) => entry.value(l10n, count),
        },
      );
    });
  }

  test('every silent_pages plural key is rendered here', () {
    expect(
      _pluralKeys(silentDirectory, 'silent'),
      _silentMessages.keys.toSet(),
    );
  });

  for (final locale in SilentLocalizations.supportedLocales) {
    test(
      'silent_pages $locale renders the count in every plural branch',
      () async {
        final l10n = await SilentLocalizations.delegate.load(locale);
        _expectCount(
          catalogue: 'silent_pages',
          locale: locale,
          messages: {
            for (final entry in _silentMessages.entries)
              entry.key: (count) => entry.value(l10n, count),
          },
        );
      },
    );
  }

  for (final locale in SendLocalizations.supportedLocales) {
    test('send $locale renders the count in every plural branch', () async {
      final l10n = await SendLocalizations.delegate.load(locale);
      _expectCount(
        catalogue: 'send_pages',
        locale: locale,
        messages: {
          for (final entry in _sendMessages.entries)
            entry.key: (count) => entry.value(l10n, count),
        },
      );
    });
  }
}
