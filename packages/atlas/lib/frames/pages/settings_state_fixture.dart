import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:material_ui/material_ui.dart';

/// Composed controls use the viewer's selection rather than private widget
/// state. The schema lists every value an offline fixture accepts.
abstract final class SettingsStateFixture {
  static const languages = [
    'English',
    'العربية',
    'Български',
    'বাংলা',
    'Čeština',
    'Deutsch',
    'Ελληνικά',
    'Español',
    'فارسی',
    'Suomi',
    'Français',
    'हिन्दी',
    'Hinglish',
    'Italiano',
    '한국어',
    'Português',
    'Português (Brasil)',
    'Русский',
    'ภาษาไทย',
    'Türkçe',
    'Українська',
    '简体中文',
    'অসমীয়া',
  ];

  static const _switch = ['on', 'off'];
  static const _invertedSwitch = ['off', 'on'];
  static const _schemas = <String, Map<String, List<String>>>{
    'settings-app': {
      'language': languages,
      'currency': ['CAD', 'USD', 'EUR'],
      'amount': ['BTC', 'fiat'],
      'unit': ['sats', 'BTC'],
      'privacy': _switch,
      'animations': _switch,
    },
    'settings-danger-zone': {
      'configuration': ['silent-unconfigured', 'silent-configured'],
      'experimental': _switch,
      'backup': _invertedSwitch,
      'ark': _switch,
      'silent': _switch,
      'network': ['route', 'mainnet', 'testnet', 'regtest'],
    },
    'settings-permissions': {
      'statistics': _invertedSwitch,
      'reports': _invertedSwitch,
      'background': _switch,
      'notifications': _invertedSwitch,
    },
    'settings-payjoin': {'send': _switch, 'buy': _switch, 'sell': _switch},
  };

  static final variantLabels = <String, Map<String, String>>{
    for (final id in _schemas.keys)
      if (id != 'settings-danger-zone') id: const {'default': 'Default'},
  };

  static bool isValid(String entry, String id) {
    final schema = _schemas[entry];
    if (schema == null) return false;
    final values = id.split('|');
    return values.length == schema.length &&
        IterableZipFixture.matches(schema.values, values);
  }

  static String label(String id) => id.split('|').join(' · ');

  static Map<String, String> read(BuildContext context, String entry) {
    final schema = _schemas[entry] ?? const <String, List<String>>{};
    final id = AtlasFixtureVariants.of(context, entry);
    if (isValid(entry, id)) {
      final values = id.split('|').iterator;
      return {
        for (final key in schema.keys)
          if (values.moveNext()) key: values.current,
      };
    }
    return {
      for (final field in schema.entries)
        field.key: field.value.contains(id) ? id : field.value.first,
    };
  }

  static void select(
    BuildContext context,
    String entry,
    Map<String, String> state,
    Map<String, String> changes,
  ) => AtlasFixtureVariants.select(
    context,
    entry,
    {...state, ...changes}.values.join('|'),
  );

  static String flag(bool enabled) => enabled ? 'on' : 'off';
}

abstract final class IterableZipFixture {
  static bool matches(Iterable<List<String>> options, List<String> values) {
    final value = values.iterator;
    return options.every(
      (allowed) => value.moveNext() && allowed.contains(value.current),
    );
  }
}
