import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

void main() {
  // BIP 350 vectors.
  test('reads Bech32m in either case, and nothing else', () {
    expect(decodeBech32m('A1LQFN3A')?.$1, 'a');
    expect(decodeBech32m('a1lqfn3a')?.$2, isEmpty);
    final (prefix, values) = decodeBech32m(
      'abcdef1l7aum6echk45nj3s0wdvt2fg8x9yrzpqzd3ryx',
    )!;
    expect(prefix, 'abcdef');
    expect(values, [for (var value = 31; value >= 0; value--) value]);

    for (final invalid in [
      '',
      '1',
      'a1lqfn3q',
      'A1lqfn3a',
      '1p2gdwpf',
      'y1b0jsk6g',
      'in1muywd',
      // A Bech32 checksum.
      'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
    ]) {
      expect(decodeBech32m(invalid), isNull, reason: invalid);
    }
  });
}
