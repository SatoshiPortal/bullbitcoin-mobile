import 'dart:async';

import 'package:bull_tor/tor.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_awake/screen_awake.dart';

import '../domain/entities/recoverbull_flow.dart';
import '../domain/recoverbull_failure.dart';
import '../l10n/context_localizations.dart';
import '../presentation/recoverbull_connection_projection.dart';
import '../presentation/recoverbull_failure_l10n.dart';
import '../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';
import '../widgets/backup_monitoring_panel.dart';
import '../widgets/recoverbull_widgets.dart';
import 'password_input_view.dart';
import 'vault_key_instead.dart';
import 'vault_provider_selection_view.dart';

const _diagnosticGrace = Duration(seconds: 5);
const _reassureAfter = Duration(seconds: 20);

/// Presents observed Tor and key-server readiness, then hands over to the flow.
class ConnectingView extends StatefulWidget {
  const ConnectingView({super.key});

  @override
  State<ConnectingView> createState() => _ConnectingViewState();
}

class _ConnectingViewState extends State<ConnectingView> {
  final _scroll = ScrollController();
  late final AppLifecycleListener _lifecycle;
  Timer? _clock;
  Timer? _diagnosticGraceTimer;
  Timer? _finale;
  DateTime _startedAt = DateTime.now();
  VaultFlowState? _prior;
  RecoverBullConnectionEvidence _evidence = noConnectionEvidence;
  bool _diagnosticSettled = false;
  bool _leaving = false;
  bool _finaleReady = false;
  bool _handoffScheduled = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _syncHandoff());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _leaving) return;
      final cubit = context.read<VaultFlowCubit>();
      _finaleReady = cubit.state.keyServer == .online;
      _observe(context, cubit.state);
      if (cubit.state.keyServer != .online) unawaited(cubit.connect());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncHandoff();
  }

  void _observe(BuildContext context, VaultFlowState state) {
    if (_leaving) return;
    final before = _prior;
    final fresh =
        state.keyServer == .connecting && before?.keyServer != .connecting;
    final evidence = observeRecoverBullConnection(_evidence, before, state);
    final diagnostic = state.keyServer == .connecting
        ? evidence.diagnostic
        : null;
    final previousDiagnostic = before?.keyServer == .connecting
        ? _evidence.diagnostic
        : null;
    if (diagnostic != previousDiagnostic || fresh) {
      _diagnosticGraceTimer?.cancel();
      _diagnosticSettled = false;
      _diagnosticGraceTimer = diagnostic == null
          ? null
          : Timer(_diagnosticGrace, () {
              if (mounted && !_leaving) {
                setState(() => _diagnosticSettled = true);
              }
            });
    }
    setState(() {
      if (fresh) _attempt++;
      if (fresh ||
          (before?.tor is TorReady) != (state.tor is TorReady) ||
          evidence.probed != _evidence.probed) {
        _startedAt = DateTime.now();
      }
      _prior = state;
      _evidence = evidence;
    });
    if (state.keyServer == .connecting) {
      _clock ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && !_leaving) setState(() {});
      });
    } else {
      _clock?.cancel();
      _clock = null;
    }
    _syncHandoff();
  }

  bool get _visible {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return (lifecycle == null || lifecycle == .resumed) &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        RecoverBullFlowScope.of(context).routeIsCurrent;
  }

  void _syncHandoff() {
    if (!mounted || _leaving || _prior?.keyServer != .online) return;
    if (!_visible) {
      // Do not continue a finale or navigate beneath another route or while
      // backgrounded. On return, consume the already observed success.
      _finale?.cancel();
      _finale = null;
      _finaleReady = true;
      return;
    }
    if (_finaleReady ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context)) {
      _finale?.cancel();
      _finale = null;
      if (_handoffScheduled) return;
      _handoffScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handoffScheduled = false;
        if (!mounted || _leaving || !_visible) return;
        _completeConnection();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    _finale ??= Timer(BullRecoverBullConnection.finaleDuration, () {
      _finale = null;
      // Paint the resolved pose in the handoff frame even if the ticker was
      // muted or missed frames. The navigation never waits for the painter.
      setState(() => _finaleReady = true);
      _syncHandoff();
    });
  }

  void _completeConnection() {
    final cubit = context.read<VaultFlowCubit>();
    final state = cubit.state;
    if (cubit.isClosed || state.keyServer != .online) return;
    _leave();
    final scope = RecoverBullFlowScope.of(context);
    final Widget next = switch (scope.flow) {
      RecoverBullFlow.secureVault => const PasswordInputView(),
      _ when state.vault != null => const PasswordInputView(),
      _ => const VaultProviderSelectionView(),
    };
    unawaited(
      Navigator.of(context)
          .pushReplacement(MaterialPageRoute<void>(builder: (_) => next)),
    );
  }

  void _leave() {
    _leaving = true;
    _clock?.cancel();
    _diagnosticGraceTimer?.cancel();
    _finale?.cancel();
  }

  @override
  void dispose() {
    _leave();
    _lifecycle.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = RecoverBullFlowScope.of(context);
    return BlocListener<VaultFlowCubit, VaultFlowState>(
      listener: _observe,
      // The scene is always dark, so the page is dark in either app theme.
      child: Theme(
        data: AppTheme.themeData(AppThemeType.dark),
        child: Scaffold(
          appBar: AppBar(
            forceMaterialTransparency: true,
            title: Text(context.loc.recoverbullTitle),
            leading: RecoverBullBackButton(onLeave: _leave),
          ),
          body: SafeArea(
            child: BlocBuilder<VaultFlowCubit, VaultFlowState>(
              builder: (context, state) => ScreenAwakeScope(
                // Screen lock would background Tor and stall its bootstrap.
                enabled: state.keyServer == .connecting,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context)
                            .copyWith(scrollbars: false),
                        child: Scrollbar(
                          controller: _scroll,
                          thumbVisibility: true,
                          child: SingleChildScrollView(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (scope.presentation.monitoring
                                    case final monitoring?)
                                  BackupMonitoringPanel(
                                    cubit: monitoring,
                                    alertsOnly: true,
                                  ),
                                _ConnectionBody(
                                  attempt: _attempt,
                                  settleFinale: _finaleReady,
                                  state: state,
                                  evidence: _evidence,
                                  diagnosticSettled: _diagnosticSettled,
                                  elapsed: DateTime.now().difference(
                                    _startedAt,
                                  ),
                                  onLeave: _leave,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    _ConnectionActions(
                      state: state,
                      evidence: _evidence,
                      diagnosticSettled: _diagnosticSettled,
                      onLeave: _leave,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionBody extends StatelessWidget {
  final int attempt;
  final bool settleFinale;
  final VaultFlowState state;
  final RecoverBullConnectionEvidence evidence;
  final bool diagnosticSettled;
  final Duration elapsed;
  final VoidCallback onLeave;

  const _ConnectionBody({
    required this.attempt,
    required this.settleFinale,
    required this.state,
    required this.evidence,
    required this.diagnosticSettled,
    required this.elapsed,
    required this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<VaultFlowCubit>();
    final loc = context.loc;
    final projection = projectRecoverBullConnection(
      state,
      evidence,
      diagnosticSettled: diagnosticSettled,
      snowflakeAvailable: cubit.snowflakeAvailable,
    );
    final scope = RecoverBullFlowScope.of(context);
    final status = switch (projection.pose) {
      BullConnectionPose.idle ||
      BullConnectionPose.held => loc.recoverbullCheckingConnection,
      BullConnectionPose.searching => loc.recoverbullTorNetwork,
      BullConnectionPose.probing => loc.recoverbullRecoverBullServer,
      BullConnectionPose.connected => loc.recoverbullConnected,
      BullConnectionPose.failed => loc.recoverbullConnectionFailed,
    };
    final labels = <BullConnectionStep>[
      if (projection.tor case final step?)
        (
          label: loc.recoverbullTorNetwork,
          state: step,
          status: switch (step) {
            BullConnectionStepState.waiting => loc.recoverbullWaiting,
            BullConnectionStepState.active => loc.recoverbullTorInitializing,
            BullConnectionStepState.held => loc.recoverbullWaiting,
            BullConnectionStepState.done => loc.recoverbullTorReady,
            BullConnectionStepState.failed => loc.recoverbullFailed,
          },
        ),
      if (projection.server case final step?)
        (
          label: loc.recoverbullServerStep,
          state: step,
          status: switch (step) {
            BullConnectionStepState.waiting ||
            BullConnectionStepState.held => loc.recoverbullWaiting,
            BullConnectionStepState.active => loc.recoverbullConnecting,
            BullConnectionStepState.done => loc.recoverbullConnected,
            BullConnectionStepState.failed => loc.recoverbullFailed,
          },
        ),
    ];
    final detail = switch (state.failure) {
      final KeyServerFailure failure when projection.server == .failed =>
        failure.technicalLabel,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TickerMode(
          enabled: scope.routeIsCurrent,
          child: BullRecoverBullConnection(
            key: ValueKey(attempt),
            pose: projection.pose,
            settleFinale: settleFinale,
            route: projection.route,
            steps: labels,
            status: status,
            filterPlate: projection.filterPlate,
            explanation: projection.pose == .connected
                ? null
                : _message(
                    context,
                    projection.message,
                    automaticFallback:
                        cubit.snowflakeAvailable &&
                        projection.tor == .held &&
                        (projection.blockage?.worthSnowflake ?? false),
                  ),
            contextLabel: switch (projection.blockage) {
              TorDiagnostic.filtering ||
              TorDiagnostic.cantReachTor => loc.torSettingsStatusCensored,
              TorDiagnostic.noInternetOrBlocked =>
                loc.torSettingsStatusNoInternetOrBlocked,
              _ => null,
            },
            transportLabel: projection.route == .snowflake
                ? loc.torSettingsActiveTransport(loc.torSettingsModeSnowflake)
                : null,
            detail: detail,
            progressLabel: projection.tor == .active
                ? loc.recoverbullPhaseNetworkInfo
                : null,
            time: switch (projection.pose) {
              BullConnectionPose.searching || BullConnectionPose.held
                  when state.tor is! TorUnavailable =>
                _time(evidence.torDeadline),
              BullConnectionPose.probing => _time(state.keyServerDeadline),
              _ => null,
            },
          ),
        ),
      ],
    );
  }

  String _time(DateTime? deadline) {
    final value = deadline?.difference(DateTime.now()) ?? elapsed;
    final time = value.isNegative ? Duration.zero : value;
    return '${time.inMinutes}:${(time.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  String _message(
    BuildContext context,
    RecoverBullConnectionMessage message, {
    required bool automaticFallback,
  }) {
    final loc = context.loc;
    return switch (message) {
      RecoverBullConnectionMessage.wait => loc.recoverbullPleaseWait,
      RecoverBullConnectionMessage.direct =>
        elapsed >= _reassureAfter
            ? loc.recoverbullLongestStep
            : loc.torSettingsModeDirectDescription,
      RecoverBullConnectionMessage.snowflake => loc.recoverbullSnowflakeSlow,
      RecoverBullConnectionMessage.filtered =>
        automaticFallback
            ? '${loc.torSettingsDescCensored} ${loc.torSettingsModeAutomaticDescription}'
            : loc.torSettingsDescCensored,
      RecoverBullConnectionMessage.ambiguous =>
        loc.torSettingsDescNoInternetOrBlocked,
      RecoverBullConnectionMessage.offline => loc.recoverbullTorOffline,
      RecoverBullConnectionMessage.clockSkewed => loc.recoverbullTorClockSkewed,
      RecoverBullConnectionMessage.bootstrap => loc.recoverbullTorCantStart,
      RecoverBullConnectionMessage.torTimeout => loc.recoverbullTorTimedOut,
      RecoverBullConnectionMessage.torStorage => loc.recoverbullTorStorage,
      RecoverBullConnectionMessage.probe => loc.recoverbullConnectingTor,
      RecoverBullConnectionMessage.failure => _failureMessage(context),
      RecoverBullConnectionMessage.proxy =>
        loc.torSettingsExternalProxyUnavailableDescription,
    };
  }

  String _failureMessage(BuildContext context) => switch (state.failure) {
    KeyServerFailure(cause: _?) && final failure => failure.toTranslated(
      context,
    ),
    KeyServerFailure(kind: KeyServerFailureKind.timeout) =>
      context.loc.recoverbullServerCircuitTimeout,
    KeyServerFailure(kind: KeyServerFailureKind.badResponse) =>
      context.loc.recoverbullServerBadResponse,
    KeyServerFailure(kind: KeyServerFailureKind.rejected) =>
      context.loc.recoverbullErrorRejected,
    final failure? => failure.toTranslated(context),
    null when evidence.probed => context.loc.recoverbullServerUnreachableTorOk,
    null => context.loc.recoverbullConnectionFailed,
  };
}

class _ConnectionActions extends StatelessWidget {
  final VaultFlowState state;
  final RecoverBullConnectionEvidence evidence;
  final bool diagnosticSettled;
  final VoidCallback onLeave;

  const _ConnectionActions({
    required this.state,
    required this.evidence,
    required this.diagnosticSettled,
    required this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<VaultFlowCubit>();
    final projection = projectRecoverBullConnection(
      state,
      evidence,
      diagnosticSettled: diagnosticSettled,
      snowflakeAvailable: cubit.snowflakeAvailable,
    );
    if (!projection.showActions) return const SizedBox.shrink();
    final loc = context.loc;
    final busy = state.keyServer == .connecting;
    final onSettings = RecoverBullFlowScope.of(context).onOpenTorSettings;
    return BullPinnedActions.bar(
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullButton.primary(
            label: loc.recoverbullNewRoute,
            wrapLabel: true,
            onPressed: busy
                ? null
                : () => unawaited(
                    cubit.connect(
                      newRoute: true,
                      restartTor: state.tor is! TorReady,
                    ),
                  ),
          ),
          if (projection.offerSnowflake) ...[
            const Gap(12),
            BullButton.secondary(
              label: loc.recoverbullUseSnowflake,
              wrapLabel: true,
              onPressed: busy
                  ? null
                  : () => unawaited(cubit.connect(viaSnowflake: true)),
            ),
          ],
          if (projection.offerSettings && onSettings != null) ...[
            const Gap(12),
            BullButton.secondary(
              label: loc.torSettingsTitle,
              wrapLabel: true,
              onPressed: onSettings,
            ),
          ],
          // The key server cannot be reached: the vault key still opens the
          // vault without it. While connecting, the PIN page offers it.
          const Gap(16),
          VaultKeyInsteadButton(onLeave: onLeave),
        ],
      ),
    );
  }
}
