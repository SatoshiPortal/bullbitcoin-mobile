import 'package:bull_tor/tor.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:network_pages/network_pages.dart';

final class TorConnectionStatusCard extends StatelessWidget {
  final TorConnectionState connection;
  final TorStatusRoute? route;
  final bool external;
  final TorTransportMode mode;
  final VoidCallback? onConnect;
  final VoidCallback? onRetry;
  final VoidCallback? onRetryOrbot;
  final TorProxyAttempt? proxyAttempt;
  final bool proxyAttemptChecking;

  const TorConnectionStatusCard({
    super.key,
    required this.connection,
    this.route,
    this.external = false,
    this.mode = TorTransportMode.automatic,
    this.onConnect,
    this.onRetry,
    this.onRetryOrbot,
    this.proxyAttempt,
    this.proxyAttemptChecking = false,
  });

  /// Whether the blockage looks like the network filtering Tor traffic.
  ///
  /// Advisory: the underlying diagnostic is best-effort upstream, so this
  /// offers an explanation, it does not assert that the user is censored.
  bool get _looksCensored => switch (connection) {
    TorConnecting(:final diagnostic) => diagnostic?.suggestsCensorship ?? false,
    // A bootstrap that gave up still carries why it gave up, and that is the
    // moment this matters most: in `direct` mode nothing falls back to
    // Snowflake, so without this the user is told to "try again" with no hint
    // that changing transport is the actual fix.
    TorUnavailable(failure: TorBootstrapFailure(:final diagnostic)) =>
      diagnostic?.suggestsCensorship ?? false,
    _ => false,
  };

  /// Tor gets nowhere through a network the device has: no internet access, or a network that blocks Tor.
  bool get _noInternetOrBlocked => switch (connection) {
    TorConnecting(diagnostic: TorDiagnostic.noInternetOrBlocked) ||
    TorUnavailable(
      failure: TorBootstrapFailure(
        diagnostic: TorDiagnostic.noInternetOrBlocked,
      ),
    ) => true,
    _ => false,
  };

  _VisualStatus get _status => switch (connection) {
    TorReady() => _VisualStatus.online,
    TorConnecting() => _VisualStatus.connecting,
    TorUnavailable() => _VisualStatus.offline,
    TorUninitialized() || TorStopped() => _VisualStatus.unknown,
  };

  /// The one reason both lines below come from, so the title and the
  /// explanation can never disagree.
  ///
  /// Order matters: Tor's own verdict on the device's network outranks what
  /// the failure type says, which in turn says more than a bare "disconnected".
  _Cause get _cause {
    if (_looksCensored) return const _FixedCause(_Reason.censored);
    if (_noInternetOrBlocked) {
      return const _FixedCause(_Reason.noInternetOrBlocked);
    }
    final diagnostic = switch (connection) {
      TorConnecting(:final diagnostic) => diagnostic,
      TorUnavailable(failure: TorBootstrapFailure(:final diagnostic)) =>
        diagnostic,
      _ => null,
    };
    if (diagnostic == TorDiagnostic.offline) {
      return const _FixedCause(_Reason.offline);
    }
    if (diagnostic == TorDiagnostic.clockSkewed) {
      return const _FixedCause(_Reason.clockSkewed);
    }
    final failure = switch (connection) {
      TorUnavailable(:final failure) => failure,
      _ => null,
    };
    final byFailure = switch (failure) {
      TorBootstrapTimeoutFailure() => const _FixedCause(_Reason.timedOut),
      TorStorageFailure() => const _FixedCause(_Reason.couldNotStart),
      TorUnexpectedFailure() ||
      TorBootstrapFailure() ||
      TorExternalProxyUnavailableFailure() => const _FixedCause(
        _Reason.notConnected,
      ),
      null => null,
    };
    if (byFailure != null) return byFailure;
    if (connection case TorConnecting(:final progress?) when progress > 0) {
      return _ProgressCause((progress * 100).round());
    }
    return switch (connection) {
      TorReady() => const _FixedCause(_Reason.connected),
      TorConnecting() => const _FixedCause(_Reason.connecting),
      TorUninitialized() || TorStopped() => const _FixedCause(_Reason.unknown),
      // Unreachable: every `TorUnavailable` carries a failure matched above.
      TorUnavailable() => const _FixedCause(_Reason.notConnected),
    };
  }

  TorStatusReason get _reason {
    if (external) {
      return switch (_status) {
        _VisualStatus.online => TorStatusReason.proxyReachable,
        _VisualStatus.connecting => TorStatusReason.proxyChecking,
        _VisualStatus.offline => TorStatusReason.proxyUnavailable,
        _VisualStatus.unknown => TorStatusReason.proxyNotChecked,
      };
    }
    return switch (_cause) {
      _ProgressCause() => TorStatusReason.connecting,
      _FixedCause(reason: _Reason.censored) => TorStatusReason.censored,
      _FixedCause(reason: _Reason.noInternetOrBlocked) =>
        TorStatusReason.noInternetOrBlocked,
      _FixedCause(reason: _Reason.offline) => TorStatusReason.offline,
      _FixedCause(reason: _Reason.clockSkewed) => TorStatusReason.clockWrong,
      _FixedCause(reason: _Reason.timedOut) => TorStatusReason.timedOut,
      _FixedCause(reason: _Reason.couldNotStart) => TorStatusReason.cantStart,
      _FixedCause(reason: _Reason.notConnected) => TorStatusReason.notConnected,
      _FixedCause(reason: _Reason.connected) => TorStatusReason.ready,
      _FixedCause(reason: _Reason.connecting) => TorStatusReason.connecting,
      _FixedCause(reason: _Reason.unknown) => TorStatusReason.notConnectedYet,
    };
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final (action, callback) = switch (status) {
      _VisualStatus.unknown when external => (TorStatusAction.verify, onRetry),
      _VisualStatus.unknown => (TorStatusAction.connect, onConnect),
      _VisualStatus.offline => (TorStatusAction.retry, onRetry),
      _VisualStatus.online => (TorStatusAction.retryOrbot, onRetryOrbot),
      _VisualStatus.connecting => (null, null),
    };
    final hasDiagnostic = switch (_cause) {
      _FixedCause(
        reason: _Reason.censored ||
            _Reason.offline ||
            _Reason.noInternetOrBlocked ||
            _Reason.clockSkewed,
      ) =>
        true,
      _ => false,
    };
    final showDescription =
        route == null ||
        status == _VisualStatus.offline ||
        (!external && status == _VisualStatus.connecting && hasDiagnostic);
    final progress = switch (_cause) {
      _ProgressCause(:final percent) when !external => percent,
      _ => null,
    };
    return TorConnectionStatus(
      data: (
        visual: switch (status) {
          _VisualStatus.online => TorStatusVisual.online,
          _VisualStatus.connecting => TorStatusVisual.connecting,
          _VisualStatus.offline => TorStatusVisual.offline,
          _VisualStatus.unknown => TorStatusVisual.unknown,
        },
        reason: _reason,
        progress: progress,
        showDescription: showDescription,
        route: route,
        snowflakeAdvice:
            !external &&
            status == _VisualStatus.offline &&
            mode == TorTransportMode.direct &&
            (_looksCensored || _noInternetOrBlocked),
        attempt: proxyAttempt,
        showProgress:
            status == _VisualStatus.connecting || proxyAttemptChecking,
        action: action != null && callback != null
            ? (kind: action, onPressed: callback)
            : null,
      ),
    );
  }
}

enum _VisualStatus { online, connecting, offline, unknown }

/// Why the card says what it says. Both the title and the description are
/// derived from one instance, so the two lines stay consistent by construction.
sealed class _Cause {
  const _Cause();
}

/// A cause that carries no progress value.
final class _FixedCause extends _Cause {
  final _Reason reason;

  const _FixedCause(this.reason);
}

/// Tor is connecting and has reported how far it got.
final class _ProgressCause extends _Cause {
  final int percent;

  const _ProgressCause(this.percent);
}

enum _Reason {
  censored,
  noInternetOrBlocked,
  offline,
  clockSkewed,
  timedOut,
  couldNotStart,
  notConnected,
  connected,
  connecting,
  unknown,
}
