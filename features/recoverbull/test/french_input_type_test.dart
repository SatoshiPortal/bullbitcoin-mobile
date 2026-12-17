import 'package:bull_recoverbull/generated/l10n/recoverbull_localizations.dart';

import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the French prompts need no gendered article for the input type',
    () async {
      final loc = await RecoverBullLocalizations.delegate.load(
        const Locale('fr'),
      );
      for (final type in [
        loc.recoverbullPIN,
        loc.recoverbullPassword,
        loc.recoverbullVaultKeyInput,
      ]) {
        final prompts = [
          loc.recoverbullEnterInput(type),
          loc.recoverbullReenterRequired(type),
          loc.recoverbullReenterConfirm(type),
          loc.recoverbullEnterToView(type),
          loc.recoverbullEnterToTest(type),
          loc.recoverbullEnterToDecrypt(type),
        ];
        for (final prompt in prompts) {
          expect(prompt, contains(type));
          expect(
            prompt,
            isNot(
              matches(
                RegExp('\\b(ton|ta|le|la|ce|cette) ${RegExp.escape(type)}'),
              ),
            ),
            reason: prompt,
          );
        }
      }
    },
  );

  test('the memorize warning only ever names a PIN or a password', () async {
    // It is shown only when sealing a new backup, where the vault key cannot
    // be chosen as input: both values are masculine, so "ce" stays correct.
    final loc = await RecoverBullLocalizations.delegate.load(
      const Locale('fr'),
    );
    for (final type in [loc.recoverbullPIN, loc.recoverbullPassword]) {
      final warning = loc.recoverbullMemorizeWarning(type);
      expect(warning, contains('ce $type'));
    }
  });
}
