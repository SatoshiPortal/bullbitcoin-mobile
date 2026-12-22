import 'dart:io';

import 'package:bb_mobile/generated/novlang/novlang_bull_ui_localizations.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullUiLocalizations, bullUiLocalizationsDelegate;
import 'package:flutter_test/flutter_test.dart';
import 'package:novlang/novlang.dart';

void main() {
  test(
    'the app composes the bull_ui novlang delegate before the stock ones',
    () {
      final source = File('lib/app.dart').readAsStringSync();
      final novlang = source.indexOf(
        RegExp(
          r'NovlangBullUiLocalizationsDelegate\(\s*novlangPolicy,\s*bullUiLocalizationsDelegate,',
        ),
      );
      expect(novlang, isNonNegative);
      expect(
        source.indexOf('...novlangLocalizationsDelegates'),
        greaterThan(novlang),
      );
    },
  );

  test(
    'the bull_ui delegate wraps the catalogue delegate in every locale',
    () async {
      for (final policy in NovlangPolicy.values) {
        final delegate = NovlangBullUiLocalizationsDelegate(
          policy,
          bullUiLocalizationsDelegate,
        );
        for (final locale in BullUiLocalizations.supportedLocales) {
          expect(delegate.isSupported(locale), isTrue);
          final base = await bullUiLocalizationsDelegate.load(locale);
          final loaded = await delegate.load(locale);
          expect(loaded.localeName, base.localeName, reason: '$policy $locale');
          // Nothing is overridden yet: every policy, apple, google and the
          // superuser, serves the catalogue untouched. The first override
          // adds its substitution assertions here.
          expect(loaded.paymentNetworkBitcoin, base.paymentNetworkBitcoin);
        }
      }
    },
  );
}
