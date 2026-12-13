import 'package:flutter/foundation.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists and exposes whether the Post-Apocalypse wallet receives by default per network.
final class PostApocalypseDefaultReceive {
  final ActiveEnvironmentReader _env;
  SharedPreferencesAsync? _prefs;
  final ValueNotifier<bool> _enabled = ValueNotifier<bool>(false);
  Future<void>? _chain;
  bool _disposed = false;

  PostApocalypseDefaultReceive({
    required ActiveEnvironmentReader activeEnvironment,
    SharedPreferencesAsync? preferences,
  }) : _env = activeEnvironment,
       _prefs = preferences;

  SharedPreferencesAsync get _store => _prefs ??= SharedPreferencesAsync();
  ValueListenable<bool> get enabled => _enabled;

  Future<bool> refresh() => _enqueue(() async {
    final net = await _network();
    var value = false;
    if (net != null) {
      try {
        value = (await _store.getBool(_key(net))) ?? false;
      } on Exception {
        value = false;
      }
    }
    if (!_disposed) _enabled.value = value;
    return value;
  });

  Future<void> setEnabled(bool value) => _enqueue(() async {
    final net = await _network();
    if (net == null) return;
    try {
      await _store.setBool(_key(net), value);
      if (!_disposed) _enabled.value = value;
    } on Exception {
      // Keep the in-memory flag aligned with storage.
    }
  });

  String _key(BitcoinNetwork n) =>
      'post_apocalypse.receives_by_default.${n.name}';

  Future<BitcoinNetwork?> _network() async =>
      switch (await _env.readActiveEnvironment()) {
        Ok(:final value) => value.bitcoinNetwork,
        Err() => null,
      };

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final prev = _chain;
    final next = prev == null ? action() : prev.then((_) => action());
    final done = next.then((_) {}, onError: (_, _) {});
    _chain = done;
    done.whenComplete(() {
      if (identical(_chain, done)) _chain = null;
    });
    return next;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _enabled.dispose();
  }
}
