import 'package:bull_tor/tor.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, LinearProgressIndicator;

import '../../network_l10n.dart';

final class TorConnectionStatusCard extends StatelessWidget {
  final TorConnectionState connection;
  final String? routeLabel;
  final bool external;
  final TorTransportMode mode;
  final VoidCallback? onConnect;
  final VoidCallback? onRetry;
  final VoidCallback? onRetryOrbot;
  final String? proxyAttemptLabel;
  final bool proxyAttemptChecking;

  const TorConnectionStatusCard({
    super.key,
    required this.connection,
    this.routeLabel,
    this.external = false,
    this.mode = TorTransportMode.automatic,
    this.onConnect,
    this.onRetry,
    this.onRetryOrbot,
    this.proxyAttemptLabel,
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

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final status = _status;
    final (icon, tone) = switch (status) {
      _VisualStatus.online => (
        Icons.check_circle_outline,
        BullStatusTone.success,
      ),
      _VisualStatus.connecting => (
        Icons.hourglass_empty,
        BullStatusTone.warning,
      ),
      _VisualStatus.offline => (Icons.error_outline, BullStatusTone.error),
      _VisualStatus.unknown => (Icons.info_outline, BullStatusTone.neutral),
    };
    final (label, callback) = switch (status) {
      _VisualStatus.unknown when external => (loc.torSettingsVerify, onRetry),
      _VisualStatus.unknown => (loc.torSettingsConnect, onConnect),
      _VisualStatus.offline => (loc.torSettingsRetry, onRetry),
      _VisualStatus.online => (loc.torSettingsRetryOrbot, onRetryOrbot),
      _VisualStatus.connecting => (null, null),
    };
    final progress = switch (connection) {
      TorConnecting(:final progress?) when progress > 0 =>
        progress.clamp(0.0, 1.0).toDouble(),
      _ => null,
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
    final statusDescription =
        routeLabel == null ||
            status == _VisualStatus.offline ||
            (!external && status == _VisualStatus.connecting && hasDiagnostic)
        ? _getStatusDescription(context)
        : null;
    final details = [
      ?statusDescription,
      ?routeLabel,
      if (!external &&
          status == _VisualStatus.offline &&
          mode == TorTransportMode.direct &&
          (_looksCensored || _noInternetOrBlocked))
        loc.torSettingsSnowflakeAdvice,
      ?proxyAttemptLabel,
    ];
    return BullStatusBlock(
      icon: icon,
      tone: tone,
      title: _getStatusTitle(context),
      description: details.isEmpty ? null : details.join('\n'),
      progress: status == _VisualStatus.connecting || proxyAttemptChecking
          ? LinearProgressIndicator(
              value: progress,
              minHeight: BullSizes.borderHairline,
              backgroundColor: context.bull.surface,
              color: context.bull.warning,
            )
          : null,
      action: label != null && callback != null
          ? BullButton.secondary(
              label: label,
              uppercase: true,
              onPressed: callback,
            )
          : null,
    );
  }

  String _getStatusTitle(BuildContext context) {
    if (external) {
      return switch (_status) {
        _VisualStatus.online => context.loc.torSettingsExternalProxyReachable,
        _VisualStatus.connecting =>
          context.loc.torSettingsExternalProxyChecking,
        _VisualStatus.offline =>
          context.loc.torSettingsExternalProxyUnavailable,
        _VisualStatus.unknown => context.loc.torSettingsExternalProxyNotChecked,
      };
    }
    return switch (_cause) {
      _ProgressCause(:final percent) =>
        context.loc.torSettingsBootstrapProgress(percent),
      _FixedCause(reason: _Reason.censored) =>
        context.loc.torSettingsStatusCensored,
      _FixedCause(reason: _Reason.noInternetOrBlocked) =>
        context.loc.torSettingsStatusNoInternetOrBlocked,
      _FixedCause(reason: _Reason.offline) =>
        context.loc.torSettingsStatusNoInternet,
      _FixedCause(reason: _Reason.clockSkewed) =>
        context.loc.torSettingsStatusClockWrong,
      _FixedCause(reason: _Reason.timedOut) =>
        context.loc.torSettingsStatusTorTimedOut,
      _FixedCause(reason: _Reason.couldNotStart) =>
        context.loc.torSettingsStatusTorCantStart,
      _FixedCause(reason: _Reason.notConnected) =>
        context.loc.torSettingsStatusTorNotConnected,
      _FixedCause(reason: _Reason.connected) =>
        context.loc.torSettingsStatusConnected,
      _FixedCause(reason: _Reason.connecting) =>
        context.loc.torSettingsStatusConnecting,
      _FixedCause(reason: _Reason.unknown) =>
        context.loc.torSettingsStatusUnknown,
    };
  }

  String? _getStatusDescription(BuildContext context) {
    if (external) {
      return switch (_status) {
        _VisualStatus.online ||
        _VisualStatus.connecting ||
        _VisualStatus.unknown => null,
        _VisualStatus.offline =>
          context.loc.torSettingsExternalProxyUnavailableDescription,
      };
    }
    return switch (_cause) {
      _ProgressCause() => context.loc.torSettingsDescConnecting,
      _FixedCause(reason: _Reason.censored) =>
        context.loc.torSettingsDescCensored,
      _FixedCause(reason: _Reason.noInternetOrBlocked) =>
        context.loc.torSettingsDescNoInternetOrBlocked,
      _FixedCause(reason: _Reason.offline) =>
        context.loc.torSettingsDescNoInternet,
      _FixedCause(reason: _Reason.clockSkewed) =>
        context.loc.torSettingsDescClockWrong,
      _FixedCause(reason: _Reason.timedOut) =>
        context.loc.torSettingsDescTorTimedOut,
      _FixedCause(reason: _Reason.couldNotStart) =>
        context.loc.torSettingsDescTorCantStart,
      _FixedCause(reason: _Reason.notConnected) =>
        context.loc.torSettingsDescTorNotConnected,
      _FixedCause(reason: _Reason.connected) =>
        context.loc.torSettingsDescConnected,
      _FixedCause(reason: _Reason.connecting) =>
        context.loc.torSettingsDescConnecting,
      _FixedCause(reason: _Reason.unknown) => null,
    };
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
