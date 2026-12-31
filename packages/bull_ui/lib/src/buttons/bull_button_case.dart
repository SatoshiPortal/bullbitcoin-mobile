import 'package:material_ui/material_ui.dart';

const _greekToned = {
  'ά': 'Α',
  'έ': 'Ε',
  'ή': 'Η',
  'ί': 'Ι',
  'ό': 'Ο',
  'ύ': 'Υ',
  'ώ': 'Ω',
  'Ά': 'Α',
  'Έ': 'Ε',
  'Ή': 'Η',
  'Ί': 'Ι',
  'Ό': 'Ο',
  'Ύ': 'Υ',
  'Ώ': 'Ω',
  'ΐ': 'Ϊ',
  'ΰ': 'Ϋ',
};

/// [text] in capitals as the language of [locale] writes them: Turkish and
/// Azerbaijani keep the dot on İ, German ß becomes SS and Greek drops the
/// tonos, which [String.toUpperCase] alone gets wrong.
String bullUpperCase(String text, Locale? locale) {
  final prepared = switch (locale?.languageCode) {
    'tr' || 'az' => text.replaceAll('i', 'İ'),
    'de' => text.replaceAll('ß', 'SS'),
    'el' => text.split('').map((c) => _greekToned[c] ?? c).join(),
    _ => text,
  };
  return prepared.toUpperCase();
}
