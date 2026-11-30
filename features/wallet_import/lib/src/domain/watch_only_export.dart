import 'dart:convert';

/// A script type a signer's JSON export offers an account for.
enum WatchOnlyScript {
  bip84('Segwit (BIP84)'),
  bip49('Nested Segwit (BIP49)'),
  bip44('Legacy (BIP44)');

  /// The standard's name, the same in every language.
  final String label;

  const WatchOnlyScript(this.label);
}

/// A signer's JSON export (Passport, Keystone and the like): one account
/// descriptor per script type, for the user to pick from.
final class WatchOnlyExport {
  /// The accounts in [WatchOnlyScript] order, never empty.
  final Map<WatchOnlyScript, String> descriptors;

  WatchOnlyExport._(Map<WatchOnlyScript, String> descriptors)
    : descriptors = Map.unmodifiable(descriptors);

  List<WatchOnlyScript> get scripts => descriptors.keys.toList();

  /// The export in [text], or null when it is not one: not a JSON object, or
  /// an object naming none of the script types.
  static WatchOnlyExport? tryParse(String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith('{')) return null;
    final Object? parsed;
    try {
      parsed = jsonDecode(trimmed);
    } on FormatException {
      return null;
    }
    if (parsed is! Map<String, dynamic>) return null;
    final descriptors = {
      for (final script in WatchOnlyScript.values)
        if (parsed[script.name] case final String descriptor)
          script: descriptor,
    };
    return descriptors.isEmpty ? null : WatchOnlyExport._(descriptors);
  }
}
