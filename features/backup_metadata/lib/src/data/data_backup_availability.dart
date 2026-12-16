import 'dart:async';

import 'package:flutter/foundation.dart';

import 'backup_metadata_store.dart';

/// Whether Data backup is offered anywhere in the app.
///
/// It is the module's own persistent switch, honoured only while the
/// developer options are on. Every consumer listens to [listenable]; none
/// reads the developer options itself. A backup already configured keeps
/// running either way, because only the screens depend on this value.
final class DataBackupAvailability {
  final BackupMetadataStore _store;
  final ValueNotifier<bool> _effective = ValueNotifier(false);
  StreamSubscription<bool>? _subscription;
  bool _enabled = false;
  final ValueNotifier<bool> _developer = ValueNotifier(false);

  DataBackupAvailability(
    this._store, {
    required bool developerOptions,
    required Stream<bool> developerOptionsChanges,
  }) {
    _developer.value = developerOptions;
    _subscription = developerOptionsChanges.listen((value) {
      _developer.value = value;
      _publish();
    });
  }

  /// The effective value: the stored switch and the developer options.
  ValueListenable<bool> get listenable => _effective;

  /// The stored switch alone, as the settings row shows it.
  bool get enabled => _enabled;

  /// Whether the developer options are on, for the row that owns the switch.
  ValueListenable<bool> get developerOptions => _developer;

  Future<void> load() async {
    _enabled = await _store.readFeatureEnabled();
    _publish();
  }

  Future<void> setEnabled(bool value) async {
    await _store.writeFeatureEnabled(value);
    _enabled = value;
    _publish();
  }

  void _publish() => _effective.value = _enabled && _developer.value;

  Future<void> dispose() async {
    await _subscription?.cancel();
    _effective.dispose();
    _developer.dispose();
  }
}
