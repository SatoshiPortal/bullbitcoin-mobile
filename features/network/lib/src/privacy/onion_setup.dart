import 'dart:async';

import 'package:bull_tor/tor.dart';

enum OnionService { electrum, mempool }

typedef OnionAddress = ({String url, bool enableSsl});

typedef SavePendingOnion = Future<bool> Function(
  OnionService service,
  OnionAddress? address,
);

enum OnionCheck { pending, verified, unreachable, wrongNetwork, notSaved }

typedef StageOnion = Future<StagedOnion?> Function(
  OnionService,
  OnionAddress,
  String? replacing,
);

enum OnionSetupPhase {
  inactive,
  connecting,
  verifying,
  connected,
  torFailed,
  serverFailed,
}

typedef OnionServerStatus = ({
  OnionService service,
  String host,
  OnionCheck check,
});

typedef OnionSetupStatus = ({
  OnionSetupPhase phase,
  double? progress,
  TorTransport? transport,
  List<OnionServerStatus> servers,
});

extension OnionSetupActions on OnionSetupStatus {
  bool get hasOnion => phase != OnionSetupPhase.inactive;

  bool get allowsWalletActions => switch (phase) {
    OnionSetupPhase.connecting || OnionSetupPhase.torFailed => false,
    _ => true,
  };
}

final class StagedOnion {
  final OnionAddress address;
  final String ownerKey;
  final Future<OnionCheck> Function() verify;
  final Future<bool> Function() remove;

  const StagedOnion(this.address, this.ownerKey, this.verify, this.remove);

  String get host => Uri.parse(
    address.url.contains('://') ? address.url : 'http://${address.url}',
  ).host;
}

/// The startup session observes Tor and independently tracks each owner probe.
/// Only one operation at a time may change the selected servers or receipts.
final class OnionSetup {
  final EmbeddedTor _tor;
  final Map<OnionService, StagedOnion> _servers;
  final SavePendingOnion _savePending;
  final StageOnion _stage;
  final _events = StreamController<OnionSetupStatus>.broadcast(sync: true);
  final _checks = <OnionService, OnionCheck>{};
  StreamSubscription<TorConnectionState>? _subscription;
  TorConnectionState _connection = const TorUninitialized();
  var _started = false;
  var _running = false;
  var _closed = false;

  OnionSetup(this._tor, this._servers, this._savePending, this._stage);

  OnionSetupStatus get current => (
    phase: onionSetupPhase(
      hasServers: _servers.isNotEmpty,
      connection: _connection,
      checks: _servers.keys.map(_check),
    ),
    progress: switch (_connection) {
      TorConnecting(:final progress) => progress,
      _ => null,
    },
    transport: switch (_connection) {
      TorConnecting(:final transport) => transport,
      _ => null,
    },
    servers: List.unmodifiable([
      for (final entry in _servers.entries)
        (service: entry.key, host: entry.value.host, check: _check(entry.key)),
    ]),
  );

  Stream<OnionSetupStatus> get states => _events.stream;

  OnionAddress? address(OnionService service) => _servers[service]?.address;

  Future<void> start({required Future<void> after}) async {
    await after;
    if (_closed || _started) return;
    _started = true;
    _subscription = _tor.states.listen(_observe);
    await _run(() async {
      _observe(await _tor.ensureReady());
      await _verify();
    });
  }

  Future<void> retry() => _run(() async {
    if (_connection is! TorReady) {
      _observe(const TorUninitialized());
      _observe(await _tor.retry());
    }
    await _verify();
  });

  Future<bool> useDefault(OnionService service) async {
    var applied = false;
    await _run(() async {
      final selected = _servers[service];
      if (selected == null) return;
      // The owner remains custom-only until this explicit user choice. Keep
      // the staged receipt if deletion fails, so restart also fails closed.
      if (!await selected.remove() || !await _savePending(service, null)) {
        _checks[service] = OnionCheck.notSaved;
        return;
      }
      _servers.remove(service);
      _checks.remove(service);
      applied = true;
    });
    return applied;
  }

  Future<bool> edit(OnionService service, OnionAddress address) async {
    var applied = false;
    await _run(() async {
      final previous = _servers[service];
      if (previous == null) return;
      final replacement = await _stage(service, address, previous.ownerKey);
      if (replacement == null) return;
      _servers[service] = replacement;
      _checks[service] = OnionCheck.pending;
      // The owner's actual configuration is already durable. A failed receipt
      // write leaves the new choice pending in this session.
      if (!await _savePending(service, address)) {
        _checks[service] = OnionCheck.notSaved;
        return;
      }
      applied = true;
    });
    if (applied) unawaited(retry());
    return applied;
  }

  OnionCheck _check(OnionService service) =>
      _checks[service] ?? OnionCheck.pending;

  void _observe(TorConnectionState connection) {
    _connection = connection;
    _publish();
    // A successful connection from the Tor settings sheet also resumes checks.
    if (connection is TorReady &&
        !_running &&
        _servers.keys.any(
          (service) => _check(service) != OnionCheck.verified,
        )) {
      unawaited(_run(_verify));
    }
  }

  Future<void> _verify() async {
    if (_connection is! TorReady || _closed) return;
    final targets = _servers.entries
        .where((entry) => _check(entry.key) != OnionCheck.verified)
        .toList();
    for (final entry in targets) {
      _checks[entry.key] = OnionCheck.pending;
    }
    _publish();
    var settlements = Future<void>.value();
    await Future.wait(
      targets.map((entry) async {
        final check = await entry.value.verify();
        // Probes complete independently; receipt updates stay serialized.
        final settlement = settlements.then((_) async {
          if (_closed) return;
          _checks[entry.key] =
              check == OnionCheck.verified &&
                  !await _savePending(entry.key, null)
              ? OnionCheck.notSaved
              : check;
          _publish();
        });
        settlements = settlement;
        await settlement;
      }),
    );
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_closed || _running || !_started) return;
    _running = true;
    try {
      await task();
    } finally {
      _running = false;
      _publish();
    }
  }

  void _publish() {
    if (!_closed) _events.add(current);
  }

  Future<void> close() async {
    _closed = true;
    await _subscription?.cancel();
    await _events.close();
  }
}

OnionSetupPhase onionSetupPhase({
  required bool hasServers,
  required TorConnectionState connection,
  required Iterable<OnionCheck> checks,
}) {
  if (!hasServers) return OnionSetupPhase.inactive;
  switch (connection) {
    case TorUnavailable() || TorStopped():
      return OnionSetupPhase.torFailed;
    case TorConnecting() || TorUninitialized():
      return OnionSetupPhase.connecting;
    case TorReady():
      if (checks.contains(OnionCheck.pending)) return OnionSetupPhase.verifying;
      if (checks.every((check) => check == OnionCheck.verified)) {
        return OnionSetupPhase.connected;
      }
      return OnionSetupPhase.serverFailed;
  }
}
