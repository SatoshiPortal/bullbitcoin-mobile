import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

void main() {
  test('normalization folds accents, sharp S and keyboard punctuation', () {
    expect(
      normalizeSearchText('  Sécurity—Straße ’PIN’ '),
      "security strasse 'pin'",
    );
  });
}
