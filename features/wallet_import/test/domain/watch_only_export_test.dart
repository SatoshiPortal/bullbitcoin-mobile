import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:wallet_import/wallet_import.dart';

void main() {
  test('reads the offered script types in a fixed order', () {
    final export = WatchOnlyExport.tryParse(
      jsonEncode({'bip44': 'legacy', 'other': 'x', 'bip84': 'segwit'}),
    );

    expect(export?.scripts, [WatchOnlyScript.bip84, WatchOnlyScript.bip44]);
    expect(export?.descriptors[WatchOnlyScript.bip84], 'segwit');
  });

  test('anything else is not an export', () {
    for (final text in [
      'tpubD6NzVbkrYhZ4X',
      '{not json',
      '[]',
      jsonEncode({'bip84': 84}),
      jsonEncode({'xpub': 'tpub'}),
    ]) {
      expect(WatchOnlyExport.tryParse(text), isNull, reason: text);
    }
  });
}
