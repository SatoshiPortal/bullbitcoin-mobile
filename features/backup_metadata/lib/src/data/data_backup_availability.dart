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
  late bool _developerOptions;

  DataBackupAvailability(
    this._store, {
    required bool developerOptions,
    required Stream<bool> developerOptionsChanges,
  }) {
    _developerOptions = developerOptions;
    _subscription = developerOptionsChanges.listen((value) {
      _developerOptions = value;
      _publish();
    });
  }

  /// The effective value: the stored switch and the developer options.
  ValueListenable<bool> get listenable => _effective;

  /// The stored switch alone, as the settings row shows it.
  bool get enabled => _enabled;

  bool get developerOptions => _developerOptions;

  Future<void> load() async {
    _enabled = await _store.readFeatureEnabled();
    _publish();
  }

  Future<void> setEnabled(bool value) async {
    await _store.writeFeatureEnabled(value);
    _enabled = value;
    _publish();
  }

  void _publish() => _effective.value = _enabled && _developerOptions;

  Future<void> dispose() async {
    await _subscription?.cancel();
    _effective.dispose();
  }
}
