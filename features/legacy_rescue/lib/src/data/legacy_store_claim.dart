import 'package:meta/meta.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The record that the current plugin owns this device's secure store.
///
/// It lives in the app's own preferences, never in a secure store, under the
/// key and value 6.10 to 6.15 used for the same statement, which is what the
/// native inspection reads back.
abstract interface class LegacyStoreClaim {
  /// Whether the record was written.
  Future<bool> record();
}

final class SharedPreferencesLegacyStoreClaim implements LegacyStoreClaim {
  static const key = 'seed_store_type';
  static const value = '{"storageLibrary":"fss10"}';

  @internal
  const SharedPreferencesLegacyStoreClaim();

  @override
  Future<bool> record() async =>
      (await SharedPreferences.getInstance()).setString(key, value);
}
