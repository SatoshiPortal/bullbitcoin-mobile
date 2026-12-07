import 'package:bull_tor/tor.dart';
import 'package:bull_ui/bull_ui.dart';

import '../domain/recoverbull_failure.dart';
import 'vault_flow_cubit.dart';

enum RecoverBullConnectionMessage {
  wait,
  direct,
  snowflake,
  filtered,
  ambiguous,
  offline,
  clockSkewed,
  bootstrap,
  torTimeout,
  torStorage,
  probe,
  failure,
  proxy,
}

/// Presentation evidence scoped to one connect request. The watched engine can
/// be shared with other flows; it does not identify the isolated probe route.
typedef RecoverBullConnectionEvidence = ({
  TorTransport? transport,
  TorDiagnostic? diagnostic,
  TorDiagnostic? blockage,
  TorUnavailable? torFailure,
  DateTime? torDeadline,
  bool probed,
});

const RecoverBullConnectionEvidence noConnectionEvidence = (
  transport: null,
  diagnostic: null,
  blockage: null,
  torFailure: null,
  torDeadline: null,
  probed: false,
);

/// Whether [state] begins a connect attempt after [before]. A superseding
/// attempt keeps the status `connecting`, so its number is compared as well.
bool startsAttempt(VaultFlowState? before, VaultFlowState state) =>
    state.keyServer == .connecting &&
    (before?.keyServer != .connecting ||
        before?.keyServerAttempt != state.keyServerAttempt);

RecoverBullConnectionEvidence observeRecoverBullConnection(
  RecoverBullConnectionEvidence previous,
  VaultFlowState? before,
  VaultFlowState state,
) {
  if (startsAttempt(before, state)) {
    previous = noConnectionEvidence;
  }
  final observed =
      state.keyServer == .connecting &&
      (before == null || !identical(before.tor, state.tor));
  final tor = state.tor;
  var transport = previous.transport;
  var diagnostic = previous.diagnostic;
  var blockage = previous.blockage;
  var torFailure = previous.torFailure;
  var torDeadline = previous.torDeadline;
  if (observed) {
    torDeadline = switch (tor) {
      TorConnecting(:final deadline) => deadline,
      _ => null,
    };
    if (tor.source == .external) {
      transport = null;
      blockage = null;
    } else {
      transport = switch (tor) {
        TorConnecting(:final transport) => transport ?? previous.transport,
        TorReady(:final route) => route.transport,
        TorUninitialized() || TorStopped() => null,
        TorUnavailable() => previous.transport,
      };
    }
    diagnostic = _liveDiagnostic(tor);
    if (diagnostic?.suggestsCensorship ?? false) {
      blockage = diagnostic;
    } else if (diagnostic == .noInternetOrBlocked) {
      blockage ??= diagnostic;
    }
    torFailure = switch (tor) {
      final TorUnavailable failed => failed,
      _ => null,
    };
  }
  return (
    transport: transport,
    diagnostic: diagnostic,
    blockage: blockage,
    torFailure: torFailure,
    torDeadline: torDeadline,
    probed: previous.probed || state.keyServerDeadline != null,
  );
}

typedef RecoverBullConnectionProjection = ({
  BullConnectionPose pose,
  BullConnectionRoute route,
  BullConnectionStepState? tor,
  BullConnectionStepState? server,
  RecoverBullConnectionMessage message,
  TorDiagnostic? blockage,
  bool filterPlate,
  bool showActions,
  bool offerSnowflake,
});

TorDiagnostic? _liveDiagnostic(TorConnectionState state) => switch (state) {
  TorConnecting(source: TorSource.embedded, :final diagnostic)
      when state.transport != .snowflake =>
    diagnostic,
  _ => null,
};

RecoverBullConnectionMessage _diagnosticMessage(TorDiagnostic diagnostic) =>
    switch (diagnostic) {
      TorDiagnostic.filtering || TorDiagnostic.cantReachTor => .filtered,
      TorDiagnostic.noInternetOrBlocked => .ambiguous,
      TorDiagnostic.offline => .offline,
      TorDiagnostic.clockSkewed => .clockSkewed,
      TorDiagnostic.cantBootstrap || TorDiagnostic.unknown => .bootstrap,
    };

RecoverBullConnectionMessage _torFailureMessage(TorFailure failure) =>
    switch (failure) {
      TorExternalProxyUnavailableFailure() =>
        RecoverBullConnectionMessage.proxy,
      TorBootstrapFailure(diagnostic: final diagnostic?) => _diagnosticMessage(
        diagnostic,
      ),
      TorBootstrapFailure() => .bootstrap,
      TorBootstrapTimeoutFailure() => RecoverBullConnectionMessage.torTimeout,
      TorStorageFailure() => RecoverBullConnectionMessage.torStorage,
      TorUnexpectedFailure() => RecoverBullConnectionMessage.bootstrap,
    };

/// A typed HTTP/SOCKS cause is emitted by the probe even when the flow's
/// observer missed the deadline notification. A generic unavailable is also
/// returned before probing and is not evidence that either stage failed.
bool _probeCause(RecoverBullFailure? failure) => switch (failure) {
  KeyServerFailure(:final cause?) => switch (cause) {
    KeyServerUnreachableCause.circuitTimeout ||
    KeyServerUnreachableCause.torNetworkUnreachable ||
    KeyServerUnreachableCause.onionUnreachable ||
    KeyServerUnreachableCause.connectionRefused ||
    KeyServerUnreachableCause.proxyGone ||
    KeyServerUnreachableCause.httpError ||
    KeyServerUnreachableCause.badResponse => true,
  },
  KeyServerFailure(:final kind) => switch (kind) {
    KeyServerFailureKind.credentials ||
    KeyServerFailureKind.timeout ||
    KeyServerFailureKind.badResponse ||
    KeyServerFailureKind.rejected => true,
    KeyServerFailureKind.locked || KeyServerFailureKind.unavailable => false,
  },
  null ||
  VaultPassphraseRequiredFailure() ||
  VaultPassphraseAcknowledgementFailure() ||
  VaultInvalidFailure() ||
  VaultDecryptionFailure() ||
  VaultSecretMissingFailure() ||
  VaultKeystoreLockedFailure() ||
  VaultStorageFailure() ||
  VaultUnsupportedSecretFailure() ||
  VaultContextChangedFailure() ||
  VaultWalletMissingFailure() ||
  VaultWalletMismatchFailure() ||
  VaultCancelledFailure() ||
  RecoverBullUnexpectedFailure() ||
  ExternalTorProxyUnavailableFailure() ||
  RecoverBullStorageFullFailure() ||
  RecoverBullStorageDamagedFailure() ||
  RecoverBullJournalFailure() => false,
};

RecoverBullConnectionProjection projectRecoverBullConnection(
  VaultFlowState state,
  RecoverBullConnectionEvidence evidence, {
  required bool diagnosticSettled,
  required bool snowflakeAvailable,
}) {
  final tor = state.tor;
  final externalFailure = state.failure is ExternalTorProxyUnavailableFailure;
  final torFailure = evidence.torFailure?.failure;
  final proxyFailure =
      externalFailure || torFailure is TorExternalProxyUnavailableFailure;
  final external = tor.source == .external || proxyFailure;
  final route = external
      ? BullConnectionRoute.neutral
      : switch (evidence.transport) {
          TorTransport.direct => BullConnectionRoute.direct,
          TorTransport.snowflake => BullConnectionRoute.snowflake,
          null => BullConnectionRoute.neutral,
        };
  final diagnostic = evidence.diagnostic;
  final blockage = evidence.blockage;
  final proofOfProbe = evidence.probed || state.keyServerDeadline != null;

  RecoverBullConnectionProjection view(
    BullConnectionPose pose,
    RecoverBullConnectionMessage message, {
    BullConnectionStepState? torStep,
    BullConnectionStepState? serverStep,
    BullConnectionRoute? displayRoute,
    TorDiagnostic? context,
    bool filterPlate = false,
    bool showActions = false,
  }) => (
    pose: pose,
    message: message,
    route: displayRoute ?? route,
    tor: torStep,
    server: serverStep,
    blockage: context,
    filterPlate: filterPlate,
    showActions: showActions,
    // Whenever the user may be waiting (Tor, probe or after a failure), and
    // it supersedes the attempt in flight. Never once connected, and never
    // under an explicit transport mode or an external proxy.
    offerSnowflake: snowflakeAvailable && !external && pose != .connected,
  );

  switch (state.keyServer) {
    case KeyServerStatus.online:
      return view(
        .connected,
        .wait,
        torStep: .done,
        serverStep: .done,
        displayRoute: .neutral,
      );
    case KeyServerStatus.unknown:
      return view(
        .idle,
        .wait,
        torStep: tor is TorReady ? .done : .waiting,
        serverStep: .waiting,
        displayRoute: .neutral,
      );
    case KeyServerStatus.offline:
      final failure = state.failure;
      if (externalFailure) {
        return view(.failed, .proxy, displayRoute: .neutral, showActions: true);
      }
      if ((failure == null || failure is KeyServerFailure) &&
          (proofOfProbe || _probeCause(failure))) {
        return view(
          .failed,
          .failure,
          torStep: .done,
          serverStep: .failed,
          displayRoute: .neutral,
          showActions: true,
        );
      }
      if (failure is KeyServerFailure &&
          failure.kind == .unavailable &&
          torFailure != null) {
        if (proxyFailure) {
          return view(
            .failed,
            .proxy,
            displayRoute: .neutral,
            showActions: true,
          );
        }
        final message = _torFailureMessage(torFailure);
        return view(
          .failed,
          message,
          torStep: .failed,
          serverStep: .waiting,
          context: message == .filtered || message == .ambiguous
              ? null
              : blockage,
          filterPlate:
              message == .filtered || (blockage?.suggestsCensorship ?? false),
          showActions: true,
        );
      }
      return view(.failed, .failure, displayRoute: .neutral, showActions: true);
    case KeyServerStatus.connecting:
      final showRetry = state.keyServerFailures > 0;
      if (proofOfProbe) {
        return view(
          .probing,
          .probe,
          torStep: .done,
          serverStep: .active,
          displayRoute: .neutral,
          showActions: showRetry,
        );
      }
      return switch (tor) {
        // The status observer can fail while bootstrap itself is still live.
        // Only the completed connection request can mark a step as failed.
        TorUnavailable() => view(
          .searching,
          .wait,
          torStep: .active,
          serverStep: .waiting,
          displayRoute: .neutral,
          showActions: showRetry,
        ),
        TorReady() => view(
          .idle,
          .wait,
          torStep: .done,
          serverStep: .waiting,
          showActions: showRetry,
        ),
        TorConnecting()
            when diagnostic != null &&
                (diagnostic.worthSnowflake || diagnosticSettled) =>
          view(
            diagnostic.worthSnowflake &&
                    !(diagnosticSettled && !snowflakeAvailable)
                ? .searching
                : .held,
            _diagnosticMessage(diagnostic),
            torStep: .held,
            serverStep: .waiting,
            context: diagnostic.worthSnowflake ? diagnostic : null,
            filterPlate: diagnostic.suggestsCensorship,
            showActions:
                showRetry ||
                (diagnosticSettled &&
                    !(diagnostic.worthSnowflake && snowflakeAvailable)),
          ),
        TorUninitialized() || TorStopped() || TorConnecting() => view(
          .searching,
          switch (route) {
            BullConnectionRoute.neutral => .wait,
            BullConnectionRoute.direct => .direct,
            BullConnectionRoute.snowflake => .snowflake,
          },
          torStep: .active,
          serverStep: .waiting,
          context: route == .snowflake ? blockage : null,
          filterPlate:
              route == .snowflake && (blockage?.suggestsCensorship ?? false),
          showActions: showRetry,
        ),
      };
  }
}
