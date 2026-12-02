import 'package:bull_ui/bull_ui.dart'
    show BullThemeX, BullButton, BullButtonSize, BullFadingLinearProgress;

import '../../../network_l10n.dart';

import 'package:bull_ui/bull_ui.dart' show Gap, BullTypographyX;
import 'package:material_ui/material_ui.dart';
import 'package:bull_tor/tor.dart';

class TorConnectionStatusCard extends StatelessWidget {
  final TorConnectionState connection;
  final String? routeLabel;
  final bool external;
  final VoidCallback? onRetry;

  const TorConnectionStatusCard({
    super.key,
    required this.connection,
    this.routeLabel,
    this.external = false,
    this.onRetry,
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

  bool get _showRetry =>
      external &&
      onRetry != null &&
      (_status == _VisualStatus.offline || _status == _VisualStatus.unknown);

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
      TorUnexpectedFailure() => const _FixedCause(_Reason.stoppedUnexpectedly),
      TorBootstrapFailure() || TorExternalProxyUnavailableFailure() =>
        const _FixedCause(_Reason.notConnected),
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Text(
              external
                  ? context.loc.torSettingsLocalProxyStatus
                  : context.loc.torSettingsConnectionStatus,
              style: context.bullType.body.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            const Gap(16),
            Row(
              children: [
                _StatusIndicator(status: _status),
                const Gap(12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        _getStatusTitle(context),
                        style: context.bullType.body
                            .copyWith(fontWeight: FontWeight.w500)
                            .copyWith(fontWeight: .w600),
                      ),
                      const Gap(4),
                      Text(
                        _getStatusDescription(context),
                        style: context.bullType.label
                            .copyWith(fontWeight: FontWeight.w400)
                            .copyWith(
                              color: context.bull.onSurface.withValues(
                                alpha: 0.7,
                              ),
                            ),
                      ),
                      if (routeLabel case final label?) ...[
                        const Gap(4),
                        Text(
                          label,
                          style: context.bullType.label.copyWith(
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const Gap(12),
            BullFadingLinearProgress(
              trigger: _status == _VisualStatus.connecting,
              backgroundColor: context.bull.surface,
              foregroundColor: context.bull.warning,
            ),
            if (_showRetry) ...[
              const Gap(12),
              Align(
                alignment: Alignment.centerRight,
                child: BullButton.secondary(
                  label: context.loc.torSettingsRetry,
                  onPressed: onRetry,
                  size: BullButtonSize.small,
                  compact: true,
                ),
              ),
            ],
          ],
        ),
      ),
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
      _FixedCause(reason: _Reason.stoppedUnexpectedly) =>
        context.loc.torSettingsStatusTorStopped,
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

  String _getStatusDescription(BuildContext context) {
    if (external) {
      return switch (_status) {
        _VisualStatus.online =>
          context.loc.torSettingsExternalProxyReachableDescription,
        _VisualStatus.connecting =>
          context.loc.torSettingsExternalProxyCheckingDescription,
        _VisualStatus.offline =>
          context.loc.torSettingsExternalProxyUnavailableDescription,
        _VisualStatus.unknown =>
          context.loc.torSettingsExternalProxyNotCheckedDescription,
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
      _FixedCause(reason: _Reason.stoppedUnexpectedly) =>
        context.loc.torSettingsDescTorStopped,
      _FixedCause(reason: _Reason.notConnected) =>
        context.loc.torSettingsDescTorNotConnected,
      _FixedCause(reason: _Reason.connected) =>
        context.loc.torSettingsDescConnected,
      _FixedCause(reason: _Reason.connecting) =>
        context.loc.torSettingsDescConnecting,
      _FixedCause(reason: _Reason.unknown) =>
        context.loc.torSettingsEmbeddedStatusUnknownDescription,
    };
  }
}

class _StatusIndicator extends StatelessWidget {
  const _StatusIndicator({required this.status});

  final _VisualStatus status;

  @override
  Widget build(BuildContext context) {
    final color = _getStatusColor(context, status);

    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        shape: .circle,
        color: color.withValues(alpha: 0.1),
      ),
      child: Center(
        child: Icon(_getStatusIcon(status), color: color, size: 24),
      ),
    );
  }

  Color _getStatusColor(BuildContext context, _VisualStatus status) {
    switch (status) {
      case _VisualStatus.online:
        return context.bull.success;
      case _VisualStatus.connecting:
        return context.bull.warning;
      case _VisualStatus.offline:
        return context.bull.error;
      case _VisualStatus.unknown:
        return context.bull.onSurface.withValues(alpha: 0.5);
    }
  }

  IconData _getStatusIcon(_VisualStatus status) {
    switch (status) {
      case _VisualStatus.online:
        return Icons.check_circle;
      case _VisualStatus.connecting:
        return Icons.hourglass_empty;
      case _VisualStatus.offline:
        return Icons.cancel;
      case _VisualStatus.unknown:
        return Icons.help_outline;
    }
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
  stoppedUnexpectedly,
  notConnected,
  connected,
  connecting,
  unknown,
}
