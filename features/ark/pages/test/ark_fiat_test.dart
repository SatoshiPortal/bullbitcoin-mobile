import 'package:ark_pages/ark_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ark_test_app.dart';

void main() {
  const fiat = ArkFiat(value: 1234.5, currencyCode: 'USD');

  Future<String> formatted(
    WidgetTester tester,
    Locale locale, {
    required bool approximate,
  }) async {
    late String text;
    await mountArk(
      tester,
      Builder(
        builder: (context) {
          text = fiat.text(context, approximate: approximate);
          return const SizedBox.shrink();
        },
      ),
      locale: locale,
    );
    return text;
  }

  testWidgets('a fiat value follows the grouping of the locale', (
    tester,
  ) async {
    expect(
      await formatted(tester, const Locale('en'), approximate: false),
      '1,234.50 USD',
    );
    expect(
      await formatted(tester, const Locale('it'), approximate: false),
      '1.234,50 USD',
    );
  });

  testWidgets('an approximation is marked with a tilde', (tester) async {
    expect(
      await formatted(tester, const Locale('en'), approximate: true),
      '~1,234.50 USD',
    );
  });
}
