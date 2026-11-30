import 'package:bull_recoverbull/bull_recoverbull.dart' show RecoverBullFeature;
import 'package:bull_recoverbull/generated/l10n/recoverbull_localizations.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:bull_recoverbull/src/presentation/recoverbull_failure_l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final locale in ['en', 'fr']) {
    testWidgets('an unavailable passkey shows the generic $locale message', (
      tester,
    ) async {
      String? expected;
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: RecoverBullFeature.localizationsDelegates,
          supportedLocales: RecoverBullLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              expected = RecoverBullLocalizations.of(context)
                  .recoverbullGenericFailure;
              return Text(
                const VaultPasskeyUnavailableFailure().toTranslated(context),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(expected, isNotEmpty);
      expect(find.text(expected ?? ''), findsOneWidget);
      expect(
        find.textContaining('VaultPasskeyUnavailableFailure'),
        findsNothing,
      );
      expect(find.textContaining('PlatformException'), findsNothing);
    });
  }
}
