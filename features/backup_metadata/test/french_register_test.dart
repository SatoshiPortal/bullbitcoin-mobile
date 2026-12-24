import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the French strings address the reader with tu, never vous', () {
    final arb = jsonDecode(
      File('pages/lib/l10n/backup_metadata_fr.arb').readAsStringSync(),
    ) as Map<String, Object?>;
    final formal = RegExp(
      r'\b(vous|votre|vos|veuillez)\b|-vous\b',
      caseSensitive: false,
    );
    final offenders = [
      for (final MapEntry(:key, :value) in arb.entries)
        if (!key.startsWith('@') && value is String && formal.hasMatch(value))
          key,
    ];
    expect(offenders, isEmpty);
  });
}
