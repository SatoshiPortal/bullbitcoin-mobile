import 'dart:async';

import 'package:bull_logger/bull_logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Default endpoint for the apocalypse canary status.
const apocalypseCanaryUrl = 'https://apocalypse.hashcover.space/status';

/// Reachability of the apocalypse canary server for Service Status.
enum ApocalypseServerStatus { notApplicable, online, offline }

/// Snapshot of apocalypse mode applicability, state, and last canary value.
final class ApocalypseState {
  final bool applies;
  final bool on;
  final bool preparing;
  final int? lastSeen;

  const ApocalypseState({
    required this.applies,
    required this.on,
    this.preparing = false,
    this.lastSeen,
  });

  const ApocalypseState.initial()
    : applies = false,
      on = false,
      preparing = false,
      lastSeen = null;

  bool get active => applies && on;

  bool get receivingOff => applies && (on || preparing);

  @override
  bool operator ==(Object other) =>
      other is ApocalypseState &&
      other.applies == applies &&
      other.on == on &&
      other.preparing == preparing &&
      other.lastSeen == lastSeen;

  @override
  int get hashCode => Object.hash(applies, on, preparing, lastSeen);
}

/// Manages apocalypse mode state driven by the canary endpoint and user override.
abstract interface class Apocalypse {
  factory Apocalypse.open({
    required Future<bool> Function() applies,
    String url = apocalypseCanaryUrl,
    Duration timeout = const Duration(seconds: 10),
    SharedPreferencesAsync? preferences,
    @visibleForTesting Future<void> Function(Duration)? delay,
  }) => _Apocalypse(
    applies,
    url,
    timeout,
    preferences ?? SharedPreferencesAsync(),
    delay ?? Future.delayed,
  );

  ValueListenable<ApocalypseState> get state;
  ValueListenable<bool> get sendingOff;
  ValueListenable<bool> get receivingOff;
  ValueListenable<bool> get warningDismissed;

  /// Whether sending is off now. Never waits for the network: it uses the
  /// saved mode, loaded from this phone first if it has not been loaded yet.
  Future<bool> sendingOffNow();

  Future<ApocalypseState> opened();
  Future<ApocalypseState> refresh();
  void dismissWarning();
  Future<void> turnOff();
  Future<void> turnOn();
  Future<ApocalypseServerStatus> checkServerStatus();
}

final class _Apocalypse implements Apocalypse {
  static const _onKey = 'apocalypse.on';
  static const _preparingKey = 'apocalypse.preparing';
  static const _lastSeenKey = 'apocalypse.last_seen';

  final Future<bool> Function() _applies;
  final String _url;
  final Duration _timeout;
  final SharedPreferencesAsync _preferences;
  final Future<void> Function(Duration) _delay;
  final ValueNotifier<ApocalypseState> _state = ValueNotifier(
    const ApocalypseState.initial(),
  );
  final ValueNotifier<bool> _sendingOff = ValueNotifier(false);
  final ValueNotifier<bool> _receivingOff = ValueNotifier(false);
  final ValueNotifier<bool> _warningDismissed = ValueNotifier(false);

  Future<ApocalypseServerStatus>? _inFlight;
  Future<void>? _load;
  Future<void> _storageChain = Future<void>.value();
  int _openEpoch = 0;

  _Apocalypse(
    this._applies,
    this._url,
    this._timeout,
    this._preferences,
    this._delay,
  ) {
    _state.addListener(() {
      _sendingOff.value = _state.value.active;
      _receivingOff.value = _state.value.receivingOff;
    });
  }

  @override
  ValueListenable<ApocalypseState> get state => _state;

  @override
  ValueListenable<bool> get sendingOff => _sendingOff;

  @override
  ValueListenable<bool> get receivingOff => _receivingOff;

  @override
  ValueListenable<bool> get warningDismissed => _warningDismissed;

  @override
  void dismissWarning() => _warningDismissed.value = true;

  @override
  Future<bool> sendingOffNow() async {
    await _ensureLoaded();
    return await _applies() && _state.value.on;
  }

  @override
  Future<ApocalypseState> opened() async {
    _warningDismissed.value = false;
    final epoch = ++_openEpoch;
    if (await _read() != ApocalypseServerStatus.online && epoch == _openEpoch) {
      unawaited(_retryOpened(epoch));
    }
    return _state.value;
  }

  Future<void> _retryOpened(int epoch) async {
    var attempt = 2;
    for (final seconds in const [15, 30, 60]) {
      await _delay(Duration(seconds: seconds));
      if (epoch != _openEpoch) return;
      final status = await _read(attempt: attempt++);
      if (status == ApocalypseServerStatus.online || epoch != _openEpoch) {
        return;
      }
    }
  }

  @override
  Future<ApocalypseState> refresh() async {
    await _read();
    return _state.value;
  }

  @override
  Future<void> turnOff() => _setMode(on: false, preparing: false);

  @override
  Future<void> turnOn() => _setMode(preparing: true);

  @override
  Future<ApocalypseServerStatus> checkServerStatus() => _read();

  Future<ApocalypseServerStatus> _read({int attempt = 1}) async {
    final status = await _readStatus();
    log.fine('Apocalypse read ${status.name} (attempt $attempt)');
    return status;
  }

  Future<bool> _readFlag(String key) async {
    try {
      return await _preferences.getBool(key) ?? false;
    } on Exception {
      log.warning('Failed to read saved apocalypse mode ($key)');
      return true;
    }
  }

  Future<void> _ensureLoaded() => _load ??= _enqueue(() async {
    final on = await _readFlag(_onKey);
    final preparing = await _readFlag(_preparingKey);
    _state.value = ApocalypseState(
      applies: await _applies(),
      on: on,
      preparing: preparing,
      lastSeen: _state.value.lastSeen,
    );
  });

  Future<ApocalypseServerStatus> _readStatus() async {
    await _ensureLoaded();
    if (!await _applies()) {
      final s = _state.value;
      _state.value = ApocalypseState(
        applies: false,
        on: s.on,
        preparing: s.preparing,
        lastSeen: s.lastSeen,
      );
      return ApocalypseServerStatus.notApplicable;
    }
    final existing = _inFlight;
    if (existing != null) return existing;
    final future = _performRead();
    _inFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight, future)) _inFlight = null;
    }
  }

  Future<ApocalypseServerStatus> _performRead() async {
    final canary = await _fetchCanary();
    late ApocalypseServerStatus status;
    await _enqueue(() async {
      var nextOn = await _readFlag(_onKey);
      final nextPreparing = await _readFlag(_preparingKey);
      var nextLast = await _readLastSeen();
      if (canary == 1) {
        if (nextLast != 1) {
          nextOn = true;
          await _preferences.setBool(_onKey, true);
        }
        nextLast = 1;
        await _preferences.setInt(_lastSeenKey, 1);
      } else if (canary == 0) {
        nextLast = 0;
        await _preferences.setInt(_lastSeenKey, 0);
      }
      final appliesNow = await _applies();
      _state.value = ApocalypseState(
        applies: appliesNow,
        on: nextOn,
        preparing: nextPreparing,
        lastSeen: nextLast,
      );
      status = !appliesNow
          ? ApocalypseServerStatus.notApplicable
          : (canary == null
                ? ApocalypseServerStatus.offline
                : ApocalypseServerStatus.online);
    });
    return status;
  }

  Future<int?> _fetchCanary() async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: _timeout,
        sendTimeout: _timeout,
        receiveTimeout: _timeout,
        responseType: ResponseType.plain,
      ),
    );
    try {
      final res = await dio.get<String>(_url).timeout(_timeout);
      if (res.statusCode != 200) return null;
      return switch (res.data?.trim()) {
        '0' => 0,
        '1' => 1,
        _ => null,
      };
    } on Exception {
      return null;
    } finally {
      dio.close(force: true);
    }
  }

  Future<void> _setMode({bool? on, required bool preparing}) async {
    await _ensureLoaded();
    return _enqueue(() async {
      final nextOn = on ?? _state.value.on;
      if (on != null) await _preferences.setBool(_onKey, nextOn);
      await _preferences.setBool(_preparingKey, preparing);
      final lastSeen = await _readLastSeen();
      _state.value = ApocalypseState(
        applies: await _applies(),
        on: nextOn,
        preparing: preparing,
        lastSeen: lastSeen,
      );
    });
  }

  Future<int?> _readLastSeen() async {
    final v = await _preferences.getInt(_lastSeenKey);
    return v == 0 || v == 1 ? v : null;
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _storageChain.then((_) => action());
    _storageChain = next.catchError((Object _) {});
    return next;
  }
}
