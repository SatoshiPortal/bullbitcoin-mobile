import 'dart:convert';
import 'dart:io';

import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:send/generated/l10n/send_localizations.dart';

Map<String, Object?> _readCatalog(Directory directory, String fileName) {
  final file = File('${directory.path}/$fileName.arb');
  if (!file.existsSync()) return const {};
  return (jsonDecode(file.readAsStringSync()) as Map<String, dynamic>)
      .cast<String, Object?>();
}

Directory _repository() {
  var dir = Directory.current.absolute;
  while (!Directory('${dir.path}/packages/bull_ui/lib/l10n').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('Repository root not found');
    dir = parent;
  }
  return dir;
}

String _pluralCategory(int value, Locale locale) => Intl.pluralLogic(
  value,
  locale: locale.toString(),
  one: 'one',
  other: 'other',
  useExplicitNumberCases: false,
);

void main() {
  final root = _repository();
  final plural = RegExp(r'\{[^,{}]+,\s*plural\s*,');
  final locales = {
    ...SendLocalizations.supportedLocales,
    ...BullUiLocalizations.supportedLocales,
  };
  final needsOwnPlural = locales.where(
    (locale) =>
        Iterable<int>.generate(201)
            .any((n) => n != 1 && _pluralCategory(n, locale) == 'one'),
  );

  for (final (member, name) in [
    ('packages/bull_ui', 'bull_ui'),
    ('features/send', 'send'),
  ]) {
    final directory = Directory('${root.path}/$member/lib/l10n');
    final english = _readCatalog(directory, '${name}_en');
    final pluralKeys = english.entries
        .where(
          (entry) =>
              !entry.key.startsWith('@') &&
              entry.value is String &&
              plural.hasMatch(entry.value as String),
        )
        .map((entry) => entry.key)
        .toList();
    for (final locale in needsOwnPlural) {
      test('$name has its own plurals for $locale', () {
        final translated = _readCatalog(directory, '${name}_$locale');
        for (final key in pluralKeys) {
          expect(translated[key], isA<String>(), reason: '$locale: $key');
          expect(translated[key], isNot(english[key]), reason: '$locale: $key');
        }
      });
    }
  }

  const counts = [0, 1, 2, 5, 21, 101];
  const expected = {
    'en': (
      'Complete',
      '1 step left',
      '# steps left',
      '# steps left',
      '# steps left',
    ),
    'as': (
      'সম্পূৰ্ণ',
      '1টা পদক্ষেপ বাকী',
      '#টা পদক্ষেপ বাকী',
      '#টা পদক্ষেপ বাকী',
      '#টা পদক্ষেপ বাকী',
    ),
    'bn': (
      'সম্পন্ন',
      '1টি ধাপ বাকি',
      '#টি ধাপ বাকি',
      '#টি ধাপ বাকি',
      '#টি ধাপ বাকি',
    ),
    'es': (
      'Completado',
      'Queda 1 paso',
      'Quedan # pasos',
      'Quedan # pasos',
      'Quedan # pasos',
    ),
    'fa': (
      'تکمیل شد',
      '1 مرحله باقی مانده است',
      '# مرحله باقی مانده است',
      '# مرحله باقی مانده است',
      '# مرحله باقی مانده است',
    ),
    'fr': (
      'Terminé',
      '1 étape restante',
      '# étapes restantes',
      '# étapes restantes',
      '# étapes restantes',
    ),
    'hi': (
      'पूरा हुआ',
      '1 चरण बाकी है',
      '# चरण बाकी हैं',
      '# चरण बाकी हैं',
      '# चरण बाकी हैं',
    ),
    'hi_Latn': (
      'Poora hua',
      '1 charan baaki hai',
      '# charan baaki hain',
      '# charan baaki hain',
      '# charan baaki hain',
    ),
    'hy': (
      'Ավարտված է',
      'Մնացել է 1 քայլ',
      'Մնացել է # քայլ',
      'Մնացել է # քայլ',
      'Մնացել է # քայլ',
    ),
    'pt': (
      'Concluído',
      'Falta 1 passo',
      'Faltam # passos',
      'Faltam # passos',
      'Faltam # passos',
    ),
    'ru': (
      'Завершено',
      'Остался 1 шаг',
      'Осталось 2 шага',
      'Осталось 5 шагов',
      'Остался # шаг',
    ),
    'uk': (
      'Завершено',
      'Залишився 1 крок',
      'Залишилося 2 кроки',
      'Залишилося 5 кроків',
      'Залишився # крок',
    ),
  };
  for (final locale in locales) {
    test('$locale renders the plural matrix with the actual count', () async {
      final kit = await BullUiLocalizations.delegate.load(
        BullUiLocalizations.delegate.isSupported(locale)
            ? locale
            : const Locale('en'),
      );
      final remaining =
          expected[locale.toString()] ??
          expected[locale.languageCode] ??
          expected['en'];
      expect(remaining, isNotNull);
      final (zero, one, two, five, rest) =
          remaining ?? (throw StateError('No expectation for $locale'));
      expect(counts.map(kit.paymentStepsLeft), [
        zero,
        one,
        two.replaceAll('#', '2'),
        five.replaceAll('#', '5'),
        rest.replaceAll('#', '21'),
        rest.replaceAll('#', '101'),
      ]);
    });
  }

  for (final (locale, remaining) in [
    (
      const Locale('ru'),
      [
        'Выбрано 0',
        'Выбрана 1',
        'Выбрано 2',
        'Выбрано 5',
        'Выбрана 21',
        'Выбрана 101',
      ],
    ),
    (
      const Locale('uk'),
      [
        'Вибрано 0',
        'Вибрано 1',
        'Вибрано 2',
        'Вибрано 5',
        'Вибрано 21',
        'Вибрано 101',
      ],
    ),
    (
      const Locale.fromSubtags(languageCode: 'hi', scriptCode: 'Latn'),
      [
        '0 chune gaye',
        '1 chuna gaya',
        '2 chune gaye',
        '5 chune gaye',
        '21 chune gaye',
        '101 chune gaye',
      ],
    ),
  ]) {
    test('$locale preserves the selected coin count', () async {
      final send = await SendLocalizations.delegate.load(locale);
      expect(counts.map(send.coinsSelectedCount), remaining);
    });
  }
}
