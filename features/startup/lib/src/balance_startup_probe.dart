import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Process-local startup harness, reachable through the VM service extension
/// `ext.bull.balanceStartup`. No identifiers, balances, keys or secrets leave
/// it: the response holds integer scalars and one boolean.
///
/// It runs in debug and profile builds when the build defines
/// `BULL_BALANCE_STARTUP_HARNESS`; a release build never publishes it.
final class BalanceStartupProbe {
  static const enabled =
      !kReleaseMode && bool.fromEnvironment('BULL_BALANCE_STARTUP_HARNESS');
  static Completer<void>? _held = bool.fromEnvironment('BULL_BALANCE_HOLD')
      ? Completer<void>()
      : null;
  static final _counts = <String, int>{};

  /// First successful completion per network, plus the RSS sampled at the
  /// latest [arm]. Static on purpose: the app keeps one history for the
  /// process even if the observing object is rebuilt.
  static final _ready = <String, int>{};

  static bool _registered = false;

  /// Injected time source, in microseconds. Production uses a [Stopwatch],
  /// whose reading is monotonic and starts at zero on each [arm].
  final int Function()? _micros;
  final int Function() _residentBytes;
  final _window = Stopwatch();
  int? _armedAtMicros;

  BalanceStartupProbe({
    @visibleForTesting int Function()? monotonicMicros,
    @visibleForTesting int Function()? residentBytes,
  }) : _micros = monotonicMicros,
       _residentBytes = residentBytes ?? (() => ProcessInfo.currentRss) {
    if (_registered) return;
    _registered = true;
    developer.registerExtension('ext.bull.balanceStartup', (_, params) async {
      switch (params['action']) {
        case 'hold':
          _held ??= Completer<void>();
        case 'release':
          release();
      }
      return developer.ServiceExtensionResponse.result(jsonEncode(_response()));
    });
  }

  /// Starts the latency window. A later [arm] reopens it, refreshes the arm
  /// RSS sample and counts another `armed`, but never rewrites a first
  /// successful completion already recorded: history stands.
  void arm() {
    _increment('armed');
    _window
      ..reset()
      ..start();
    _armedAtMicros = _nowMicros();
    _ready['armRssBytes'] = _residentBytes();
  }

  void initialized(bool ok) => _increment(ok ? 'initialized' : 'initRefused');
  void invalidate() => _increment('invalidations');
  void attempt() => _increment('attempted');

  /// [ok] marks the first published or loaded value for the wallet, not the
  /// first UI frame that renders it: the harness measures the data path.
  void completed(bool ok, {required bool liquid}) {
    _increment(ok ? 'retained' : 'refused');
    if (!ok) return;
    _increment(liquid ? 'liquidRetained' : 'bitcoinRetained');
    final network = liquid ? 'liquid' : 'bitcoin';
    if (_ready.containsKey('${network}ReadyMs')) return;
    final armedAt = _armedAtMicros;
    if (armedAt == null) return;
    final resident = _residentBytes();
    _ready['${network}ReadyMs'] = (_nowMicros() - armedAt) ~/ 1000;
    _ready['${network}ReadyRssBytes'] = resident;
    if (_ready['armRssBytes'] case final armRss?) {
      _ready['${network}ReadyRssDeltaBytes'] = resident - armRss;
    }
  }

  Future<void> beforeDemand() async {
    if (_held case final held?) {
      _increment('blocked');
      await held.future;
    }
  }

  void release() {
    final held = _held;
    _held = null;
    held?.complete();
  }

  /// Exactly what the extension publishes.
  @visibleForTesting
  static Map<String, Object> response() => _response();

  /// Clears every counter and measurement. App code never needs this: one
  /// process keeps one history. Tests start from a known state with it.
  @visibleForTesting
  static void reset() {
    _counts.clear();
    _ready.clear();
  }

  static Map<String, Object> _response() => {
    ..._counts,
    ..._ready,
    'held': _held != null,
  };

  int _nowMicros() => _micros?.call() ?? _window.elapsedMicroseconds;

  void _increment(String key) =>
      _counts.update(key, (value) => value + 1, ifAbsent: () => 1);
}
