import 'dart:async';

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
  final int? lastSeen;

  const ApocalypseState({
    required this.applies,
    required this.on,
    this.lastSeen,
  });

  const ApocalypseState.initial()
    : applies = false,
      on = false,
      lastSeen = null;

  bool get active => applies && on;

  @override
  bool operator ==(Object other) =>
      other is ApocalypseState &&
      other.applies == applies &&
      other.on == on &&
      other.lastSeen == lastSeen;

  @override
  int get hashCode => Object.hash(applies, on, lastSeen);
}

/// Manages apocalypse mode state driven by the canary endpoint and user override.
abstract interface class Apocalypse {
  factory Apocalypse.open({
    required Future<bool> Function() applies,
    String url = apocalypseCanaryUrl,
    Duration timeout = const Duration(seconds: 10),
    SharedPreferencesAsync? preferences,
  }) => _Apocalypse(
    applies,
    url,
    timeout,
    preferences ?? SharedPreferencesAsync(),
  );

  ValueListenable<ApocalypseState> get state;
  ValueListenable<bool> get sendingOff;
  ValueListenable<bool> get warningDismissed;
  Future<ApocalypseState> opened();
  Future<ApocalypseState> refresh();
  void dismissWarning();
  Future<void> turnOff();
  Future<void> turnOn();
  Future<ApocalypseServerStatus> checkServerStatus();
}

final class _Apocalypse implements Apocalypse {
  static const _onKey = 'apocalypse.on';
  static const _lastSeenKey = 'apocalypse.last_seen';

  final Future<bool> Function() _applies;
  final String _url;
  final Duration _timeout;
  final SharedPreferencesAsync _preferences;
  final ValueNotifier<ApocalypseState> _state = ValueNotifier(
    const ApocalypseState.initial(),
  );
  final ValueNotifier<bool> _sendingOff = ValueNotifier(false);
  final ValueNotifier<bool> _warningDismissed = ValueNotifier(false);

  Future<ApocalypseServerStatus>? _inFlight;
  Future<void> _storageChain = Future<void>.value();

  _Apocalypse(this._applies, this._url, this._timeout, this._preferences) {
    _state.addListener(() => _sendingOff.value = _state.value.active);
  }

  @override
  ValueListenable<ApocalypseState> get state => _state;

  @override
  ValueListenable<bool> get sendingOff => _sendingOff;

  @override
  ValueListenable<bool> get warningDismissed => _warningDismissed;

  @override
  void dismissWarning() => _warningDismissed.value = true;

  @override
  Future<ApocalypseState> opened() {
    _warningDismissed.value = false;
    return refresh();
  }

  @override
  Future<ApocalypseState> refresh() async {
    await _read();
    return _state.value;
  }

  @override
  Future<void> turnOff() => _setOn(false);

  @override
  Future<void> turnOn() => _setOn(true);

  @override
  Future<ApocalypseServerStatus> checkServerStatus() => _read();

  Future<ApocalypseServerStatus> _read() async {
    if (!await _applies()) {
      final s = _state.value;
      _state.value = ApocalypseState(
        applies: false,
        on: s.on,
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
      var nextOn = await _preferences.getBool(_onKey) ?? false;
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

  Future<void> _setOn(bool value) => _enqueue(() async {
    await _preferences.setBool(_onKey, value);
    final lastSeen = await _readLastSeen();
    _state.value = ApocalypseState(
      applies: await _applies(),
      on: value,
      lastSeen: lastSeen,
    );
  });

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
