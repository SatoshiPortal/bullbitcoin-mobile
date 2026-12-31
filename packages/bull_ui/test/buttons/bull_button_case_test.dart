import 'package:bull_ui/src/buttons/bull_button_case.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('English is plain capitals', () {
    expect(bullUpperCase('Continue', const Locale('en')), 'CONTINUE');
    expect(bullUpperCase('Continue', null), 'CONTINUE');
  });

  test('Turkish and Azerbaijani keep the dot on İ', () {
    expect(bullUpperCase('Emri iptal et', const Locale('tr')), 'EMRİ İPTAL ET');
    expect(bullUpperCase('Gizli SEPA’yı', const Locale('tr')), 'GİZLİ SEPA’YI');
    expect(bullUpperCase('ileri', const Locale('az')), 'İLERİ');
  });

  test('German ß becomes SS', () {
    expect(bullUpperCase('Schließen', const Locale('de')), 'SCHLIESSEN');
  });

  test('Greek capitals drop the tonos and keep the diaeresis', () {
    expect(bullUpperCase('Συνέχεια', const Locale('el')), 'ΣΥΝΕΧΕΙΑ');
    expect(bullUpperCase('Ακύρωση', const Locale('el')), 'ΑΚΥΡΩΣΗ');
    expect(bullUpperCase('ΐ', const Locale('el')), 'Ϊ');
  });
}
