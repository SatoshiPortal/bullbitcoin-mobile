import 'package:preferences/preferences.dart'
    show AmountDisplayPreferencesReader;
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The user's bitcoin unit as it changes; an unreadable preference keeps
/// the last one.
Stream<BitcoinUnit> exchangeBitcoinUnits(
  AmountDisplayPreferencesReader reader,
) => reader
    .watchDisplayPreferences()
    .map((result) => result.fold((value) => value.bitcoinUnit, (_) => null))
    .where((unit) => unit != null)
    .cast<BitcoinUnit>()
    .distinct();
