import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:recoverbull_pages/recoverbull_pages.dart'
    show RecoverBullLocalizations;

void main() {
  test('every locale spells the product RecoverBull', () {
    final offenders = <String>[];
    final catalogues = Directory('lib/l10n')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.arb'));
    expect(
      catalogues.map((file) => file.uri.pathSegments.last),
      unorderedEquals([
        for (final locale in RecoverBullLocalizations.supportedLocales)
          'recoverbull_$locale.arb',
      ]),
    );
    for (final file in catalogues) {
      final arb = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      expect(
        arb['recoverbullSettingsTitle'],
        isA<String>().having((title) => title.trim(), 'title', isNotEmpty),
        reason: file.path,
      );
      for (final MapEntry(:key, :value) in arb.entries) {
        // The recoverbull.com domain keeps its own spelling.
        if (!key.startsWith('@') &&
            value is String &&
            RegExp(r'Recoverbull(?!\.com)').hasMatch(value)) {
          offenders.add('${file.uri.pathSegments.last}:$key');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
