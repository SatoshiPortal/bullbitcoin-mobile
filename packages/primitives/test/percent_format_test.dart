import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

void main() {
  test('a rate keeps at most two decimals and no trailing zeros', () {
    expect(FormatAmount.percent(0.25, locale: 'en'), '0.25%');
    expect(FormatAmount.percent(0.4, locale: 'en'), '0.4%');
    expect(FormatAmount.percent(1, locale: 'en'), '1%');
    expect(FormatAmount.percent(0.25001, locale: 'en'), '0.25%');
    expect(FormatAmount.percent(0.256, locale: 'en'), '0.26%');
    expect(FormatAmount.percent(0, locale: 'en'), '0%');
  });

  test('a rate follows the number format of its locale', () {
    final french = FormatAmount.percent(0.25, locale: 'fr');
    expect(french, startsWith('0,25'));
    expect(french, endsWith('%'));
    expect(FormatAmount.percent(0.5, locale: 'es'), startsWith('0,5'));
  });

  test('an unknown, negative or non-finite rate has no text', () {
    expect(FormatAmount.percent(null), isNull);
    expect(FormatAmount.percent(-0.1), isNull);
    expect(FormatAmount.percent(double.nan), isNull);
    expect(FormatAmount.percent(double.infinity), isNull);
  });
}
