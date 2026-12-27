import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Stores the wizard's pending choices as one versioned preferences value.
final class WizardLocalDatasourceImpl {
  static const _versionKey = 'wizard_completed_version';
  static const _payloadKey = 'wizard_pending_payload';

  // Older builds staged each field independently. Import their recognized
  // keys, keeping invalidated/retired fields (such as Tor transport) out.
  static const _legacyFields = {
    'version': 'version',
    'language': 'language',
    'themeMode': 'theme_mode',
    'currency': 'currency',
    'reporting': 'error_reporting',
    'exchange': 'exchange_access',
    'background': 'background_tasks',
    'network': 'network',
    'screenPrivacy': 'screen_privacy',
    'electrumUrl': 'electrum_url',
    'electrumSsl': 'electrum_ssl',
    'mempoolUrl': 'mempool_url',
    'mempoolSsl': 'mempool_ssl',
  };

  /// Keys written during fresh-install bootstrap before the wizard runs (for
  /// example the Android `legacy_rescue` store claim). Their presence alone is
  /// not evidence of a previous installation.
  static const _bootstrapKeys = {'seed_store_type'};

  /// Restored preferences are prior-install evidence even without a database.
  Future<bool> hasStoredPreferences() async =>
      (await SharedPreferences.getInstance()).getKeys().any(
        (key) => !_bootstrapKeys.contains(key),
      );

  Future<int?> readCompletedVersion() async =>
      (await SharedPreferences.getInstance()).getInt(_versionKey);

  Future<void> writeCompletedVersion(int version) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setInt(_versionKey, version)) {
      throw Exception('Could not persist the wizard completion marker');
    }
  }

  Future<Map<String, Object?>> readPendingRecord() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.get(_payloadKey) case final payload?) {
      if (payload is! String) {
        throw const FormatException('Invalid pending wizard record');
      }
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, Object?>) {
        throw const FormatException('Invalid pending wizard record');
      }
      return decoded;
    }
    return {
      for (final entry in _legacyFields.entries)
        entry.key: ?prefs.get('wizard_pending_${entry.value}'),
    };
  }

  Future<void> writePendingRecord(Map<String, Object?> record) async {
    final prefs = await SharedPreferences.getInstance();
    final legacy = [
      for (final name in _legacyFields.values)
        if (prefs.containsKey('wizard_pending_$name')) 'wizard_pending_$name',
    ];
    if (record.isEmpty && legacy.isEmpty && !prefs.containsKey(_payloadKey)) {
      return;
    }
    try {
      // Until this write succeeds, do not remove or change any other key.
      // An empty record masks legacy values across an interrupted cleanup.
      if (!await prefs.setString(_payloadKey, jsonEncode(record))) {
        throw Exception('Could not persist wizard preferences');
      }
    } on Exception {
      // SharedPreferences changes its in-memory cache before the write.
      await prefs.reload();
      rethrow;
    }

    var cleaned = true;
    for (final key in legacy) {
      try {
        if (!await prefs.remove(key)) cleaned = false;
      } on Exception {
        cleaned = false; // The committed payload still supersedes this key.
      }
    }
    // Keep an empty tombstone after legacy cleanup so a future run cannot
    // resurrect a key whose removal failed in an earlier process.
    if (record.isEmpty && cleaned) {
      // Removal is safe only after re-reading persisted keys (the prior
      // cleanup could have removed a legacy key from memory but not on disk).
      try {
        await prefs.reload();
        if (!_legacyFields.values.any(
          (name) => prefs.containsKey('wizard_pending_$name'),
        )) {
          await prefs.remove(_payloadKey);
        }
      } on Exception {
        // The committed tombstone is enough; cleanup is optional.
      }
    }
  }
}
