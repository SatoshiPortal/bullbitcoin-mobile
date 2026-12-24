import 'dart:convert';
import 'dart:io';

import 'package:coins_pages/coins_pages.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Coins plurals show the count they are given, in every locale.
///
/// A literal in a branch (`=1{1 coin}`) prints 1 when the locale's `one`
/// category also covers 0, and a native digit for a count that every other
/// branch prints in ASCII. Arabic names 0, 1 and 2 in words and is the only
/// exception, for those counts. No category branch spells a count either:
/// its number is always `{count}`.
void main() {
  const counts = [0, 1, 2, 5, 21, 101];
  final messages = <String, String Function(CoinsLocalizations, int)>{
    'coinsSummaryCoinsCount': (loc, n) => loc.coinsSummaryCoinsCount(n),
    'coinsUnspentOutputsCount': (loc, n) => loc.coinsUnspentOutputsCount(n),
    'coinsFreezeConfirmTitle': (loc, n) => loc.coinsFreezeConfirmTitle(n),
    'coinsFrozenToast': (loc, n) => loc.coinsFrozenToast(n),
    'coinsUnfrozenToast': (loc, n) => loc.coinsUnfrozenToast(n),
    'coinsSelectedCount': (loc, n) => loc.coinsSelectedCount(n),
    'coinsConfsCount': (loc, n) => loc.coinsConfsCount(n),
  };
  for (final locale in CoinsLocalizations.supportedLocales) {
    test('the Coins plural categories spell no number in $locale', () {
      final catalog = jsonDecode(
        File('lib/l10n/coins_$locale.arb').readAsStringSync(),
      ) as Map<String, dynamic>;
      // A category (`one`, `few`, ...) covers more than one count in some
      // locales, unlike an exact `=1` branch.
      final category = RegExp(r'(?:zero|one|two|few|many|other)\{([^{}]*)\}');
      final digit = RegExp(r'\p{Nd}', unicode: true);
      for (final key in messages.keys) {
        final text = '${catalog[key]}'.replaceAll('{count}', '');
        for (final branch in category.allMatches(text)) {
          expect(
            branch.group(1),
            isNot(matches(digit)),
            reason: '$locale $key',
          );
        }
      }
    });
    test('the Coins plurals print the count in $locale', () async {
      final loc = await CoinsLocalizations.delegate.load(locale);
      for (final MapEntry(:key, value: message) in messages.entries) {
        for (final count in counts) {
          if (locale.languageCode == 'ar' && count < 3) continue;
          expect(
            message(loc, count),
            contains('$count'),
            reason: '$locale $key $count',
          );
        }
      }
    });
  }
}
