import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:bull_recoverbull/src/presentation/recoverbull_connection_projection.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_cubit.dart';
import 'package:bull_tor/tor.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';

const _direct = TorConnecting(source: .embedded, transport: .direct);
const _snowflake = TorConnecting(source: .embedded, transport: .snowflake);

TorConnecting _diagnostic(TorDiagnostic diagnostic) => TorConnecting(
  source: .embedded,
  transport: .direct,
  diagnostic: diagnostic,
);

TorUnavailable _unavailable(TorFailure failure) =>
    TorUnavailable(source: .embedded, failure: failure);

VaultFlowState _watch(TorConnectionState tor) =>
    VaultFlowState(keyServer: .connecting, tor: tor);

RecoverBullConnectionProjection _finishTor(
  TorUnavailable failure, {
  VaultFlowState? before,
  RecoverBullConnectionEvidence evidence = noConnectionEvidence,
}) {
  final pending = _watch(failure);
  final observed = observeRecoverBullConnection(evidence, before, pending);
  return _project(
    VaultFlowState(
      keyServer: .offline,
      tor: failure,
      failure: const KeyServerFailure(.unavailable),
    ),
    before: pending,
    evidence: observed,
  );
}

RecoverBullConnectionProjection _project(
  VaultFlowState state, {
  VaultFlowState? before,
  RecoverBullConnectionEvidence evidence = noConnectionEvidence,
  bool settled = true,
  bool automatic = true,
}) => projectRecoverBullConnection(
  state,
  observeRecoverBullConnection(evidence, before, state),
  diagnosticSettled: settled,
  snowflakeAvailable: automatic,
);

void main() {
  final ready = TorReady(
    TorRoute(
      source: .embedded,
      endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9050),
      evidence: .embeddedBootstrap,
      transport: .direct,
    ),
  );

  test('observer failure can recover to readiness and a successful probe', () {
    final statusError = _watch(_unavailable(const TorUnexpectedFailure()));
    var evidence = observeRecoverBullConnection(
      noConnectionEvidence,
      null,
      statusError,
    );
    final live = _project(statusError);
    expect(live.pose, BullConnectionPose.searching);
    expect(live.route, BullConnectionRoute.neutral);
    expect(live.tor, BullConnectionStepState.active);
    expect(live.showActions, isFalse);
    final resumed = _watch(ready);
    evidence = observeRecoverBullConnection(evidence, statusError, resumed);
    expect(evidence.torFailure, isNull);
    final probing = VaultFlowState(
      keyServer: .connecting,
      tor: ready,
      keyServerDeadline: DateTime(2026),
    );
    expect(
      _project(probing, before: resumed, evidence: evidence).pose,
      BullConnectionPose.probing,
    );
    expect(
      _project(const VaultFlowState(keyServer: .online)).pose,
      BullConnectionPose.connected,
    );
  });

  for (final (failure, expected) in [
    (const TorStorageFailure(), RecoverBullConnectionMessage.torStorage),
    (
      const TorBootstrapTimeoutFailure(),
      RecoverBullConnectionMessage.torTimeout,
    ),
    (
      const TorBootstrapFailure(null, TorDiagnostic.clockSkewed),
      RecoverBullConnectionMessage.clockSkewed,
    ),
    (const TorBootstrapFailure(), RecoverBullConnectionMessage.bootstrap),
  ]) {
    test(
      'earlier filtering does not overwrite terminal ${failure.runtimeType}',
      () {
        final blocked = _watch(_diagnostic(.filtering));
        final pending = _watch(_unavailable(failure));
        var evidence = observeRecoverBullConnection(
          noConnectionEvidence,
          null,
          blocked,
        );
        evidence = observeRecoverBullConnection(evidence, blocked, pending);
        final result = _project(
          VaultFlowState(
            keyServer: .offline,
            tor: pending.tor,
            failure: const KeyServerFailure(.unavailable),
          ),
          before: pending,
          evidence: evidence,
        );
        expect(result.message, expected);
        expect(result.blockage, TorDiagnostic.filtering);
        expect(result.filterPlate, isTrue);
        expect(result.tor, BullConnectionStepState.failed);
      },
    );
  }

  test(
    'idle, stopped, starting, direct progress and ready precede the probe',
    () {
      for (final tor in [
        const TorUninitialized(),
        const TorStopped(.embedded),
      ]) {
        final idle = _project(VaultFlowState(tor: tor));
        expect(
          (idle.pose, idle.tor, idle.server),
          (
            BullConnectionPose.idle,
            BullConnectionStepState.waiting,
            BullConnectionStepState.waiting,
          ),
        );
        final starting = _project(_watch(tor));
        expect(starting.pose, BullConnectionPose.searching);
        expect(starting.route, BullConnectionRoute.neutral);
      }
      for (final progress in [null, 0.0, .37]) {
        final direct = _project(
          _watch(
            TorConnecting(
              source: .embedded,
              transport: .direct,
              progress: progress,
            ),
          ),
        );
        expect(direct.route, BullConnectionRoute.direct);
        expect(direct.tor, BullConnectionStepState.active);
      }
      final opening = _project(_watch(ready));
      expect(opening.tor, BullConnectionStepState.done);
      expect(opening.server, BullConnectionStepState.waiting);
      final probing = _project(
        VaultFlowState(
          keyServer: .connecting,
          tor: ready,
          keyServerDeadline: DateTime(2026),
        ),
      );
      expect(probing.pose, BullConnectionPose.probing);
      expect(probing.server, BullConnectionStepState.active);
      expect(probing.route, BullConnectionRoute.neutral);
      expect(probing.offerSnowflake, isTrue, reason: 'the user is waiting');
      final online = _project(const VaultFlowState(keyServer: .online));
      expect(online.pose, BullConnectionPose.connected);
      expect(online.tor, BullConnectionStepState.done);
      expect(online.server, BullConnectionStepState.done);
      expect(online.offerSnowflake, isFalse, reason: 'already connected');
    },
  );

  const diagnoses = {
    TorDiagnostic.filtering: RecoverBullConnectionMessage.filtered,
    TorDiagnostic.cantReachTor: RecoverBullConnectionMessage.filtered,
    TorDiagnostic.noInternetOrBlocked: RecoverBullConnectionMessage.ambiguous,
    TorDiagnostic.offline: RecoverBullConnectionMessage.offline,
    TorDiagnostic.clockSkewed: RecoverBullConnectionMessage.clockSkewed,
    TorDiagnostic.cantBootstrap: RecoverBullConnectionMessage.bootstrap,
    TorDiagnostic.unknown: RecoverBullConnectionMessage.bootstrap,
  };
  for (final diagnostic in TorDiagnostic.values) {
    test('${diagnostic.name}: grace, held, resolved, terminal', () {
      final state = _watch(_diagnostic(diagnostic));
      final early = _project(state, settled: false);
      expect(early.pose, BullConnectionPose.searching);
      expect(early.showActions, isFalse);
      final held = _project(state, automatic: false);
      expect(held.pose, BullConnectionPose.held);
      expect(held.tor, BullConnectionStepState.held);
      expect(held.server, BullConnectionStepState.waiting);
      expect(held.message, diagnoses[diagnostic]);
      expect(held.filterPlate, diagnostic.suggestsCensorship);
      expect(held.showActions, isTrue);
      expect(held.offerSnowflake, isFalse);
      final evidence = observeRecoverBullConnection(
        noConnectionEvidence,
        null,
        state,
      );
      final resumed = _project(
        _watch(_direct),
        before: state,
        evidence: evidence,
      );
      expect(resumed.pose, BullConnectionPose.searching);
      expect(resumed.blockage, isNull);
      expect(resumed.filterPlate, isFalse);
      final failed = _finishTor(
        _unavailable(TorBootstrapFailure(null, diagnostic)),
      );
      expect(failed.tor, BullConnectionStepState.failed);
      expect(failed.server, BullConnectionStepState.waiting);
      expect(failed.message, diagnoses[diagnostic]);
    });
  }

  for (final (failure, message) in [
    (
      const TorBootstrapTimeoutFailure(),
      RecoverBullConnectionMessage.torTimeout,
    ),
    (const TorStorageFailure(), RecoverBullConnectionMessage.torStorage),
    (const TorUnexpectedFailure(), RecoverBullConnectionMessage.bootstrap),
    (const TorBootstrapFailure(), RecoverBullConnectionMessage.bootstrap),
  ]) {
    test(
      '$message: only Tor failed, including when server returns offline',
      () {
        final current = _watch(_unavailable(failure));
        final evidence = observeRecoverBullConnection(
          noConnectionEvidence,
          null,
          current,
        );
        final terminal = _project(
          VaultFlowState(
            keyServer: .offline,
            tor: current.tor,
            failure: const KeyServerFailure(.unavailable),
          ),
          before: current,
          evidence: evidence,
        );
        expect(terminal.message, message);
        expect(terminal.tor, BullConnectionStepState.failed);
        expect(terminal.server, BullConnectionStepState.waiting);
        expect(terminal.offerSnowflake, isTrue);
      },
    );
  }

  for (final diagnostic in [
    null,
    TorDiagnostic.filtering,
    TorDiagnostic.noInternetOrBlocked,
  ]) {
    test('Snowflake switch with previous verdict $diagnostic', () {
      final original = _watch(
        diagnostic == null ? _direct : _diagnostic(diagnostic),
      );
      final evidence = observeRecoverBullConnection(
        noConnectionEvidence,
        null,
        original,
      );
      final switched = _watch(
        const TorConnecting(
          source: .embedded,
          transport: .snowflake,
          circumvention: true,
          diagnostic: .cantBootstrap,
        ),
      );
      final path = _project(switched, before: original, evidence: evidence);
      expect(path.route, BullConnectionRoute.snowflake);
      expect(path.pose, BullConnectionPose.searching);
      expect(path.blockage, diagnostic);
      expect(path.filterPlate, diagnostic == .filtering);
      final retained = observeRecoverBullConnection(
        evidence,
        original,
        switched,
      );
      final failed = _finishTor(
        _unavailable(const TorBootstrapFailure()),
        before: switched,
        evidence: retained,
      );
      expect(failed.route, BullConnectionRoute.snowflake);
      expect(failed.tor, BullConnectionStepState.failed);
      expect(failed.filterPlate, diagnostic == .filtering);
      expect(failed.message, RecoverBullConnectionMessage.bootstrap);
      expect(failed.blockage, diagnostic);
    });
  }

  test('explicit Snowflake has no filter verdict; external stays neutral', () {
    final explicit = _project(_watch(_snowflake), automatic: false);
    expect(explicit.route, BullConnectionRoute.snowflake);
    expect(explicit.blockage, isNull);
    final external = _project(_watch(const TorConnecting(source: .external)));
    expect(external.route, BullConnectionRoute.neutral);
    final proxy = _project(
      const VaultFlowState(
        keyServer: .offline,
        failure: ExternalTorProxyUnavailableFailure(),
      ),
    );
    expect(proxy.message, RecoverBullConnectionMessage.proxy);
    expect(proxy.tor, isNull);
    expect(proxy.server, isNull);
    expect(proxy.offerSnowflake, isFalse);
    final externalPending = _project(
      _watch(
        const TorUnavailable(
          source: .external,
          failure: TorExternalProxyUnavailableFailure(),
        ),
      ),
    );
    expect(externalPending.pose, BullConnectionPose.searching);
    expect(externalPending.tor, BullConnectionStepState.active);
    final externalFailure = _finishTor(
      const TorUnavailable(
        source: .external,
        failure: TorExternalProxyUnavailableFailure(),
      ),
    );
    expect(externalFailure.message, RecoverBullConnectionMessage.proxy);
    expect(externalFailure.tor, isNull);
  });

  for (final cause in KeyServerUnreachableCause.values) {
    test('${cause.name}: only the server step failed', () {
      final state = _project(
        VaultFlowState(
          keyServer: .offline,
          failure: KeyServerFailure(.unavailable, cause: cause),
        ),
      );
      expect(state.pose, BullConnectionPose.failed);
      expect(state.route, BullConnectionRoute.neutral);
      expect(state.tor, BullConnectionStepState.done);
      expect(state.server, BullConnectionStepState.failed);
      expect(state.offerSnowflake, isTrue);
    });
  }

  for (final kind in [
    KeyServerFailureKind.credentials,
    KeyServerFailureKind.rejected,
    KeyServerFailureKind.timeout,
    KeyServerFailureKind.badResponse,
    KeyServerFailureKind.unavailable,
  ]) {
    test('$kind after a real probe', () {
      final probing = VaultFlowState(
        keyServer: .connecting,
        keyServerDeadline: DateTime(2026),
      );
      final evidence = observeRecoverBullConnection(
        noConnectionEvidence,
        null,
        probing,
      );
      final failed = _project(
        VaultFlowState(keyServer: .offline, failure: KeyServerFailure(kind)),
        before: probing,
        evidence: evidence,
      );
      expect(failed.server, BullConnectionStepState.failed);
      expect(failed.route, BullConnectionRoute.neutral);
    });
  }

  for (final failure in const [
    VaultInvalidFailure(),
    VaultContextChangedFailure(),
    VaultStorageFailure(),
    RecoverBullStorageFullFailure(),
    RecoverBullStorageDamagedFailure(),
    RecoverBullJournalFailure(),
    KeyServerFailure(.unavailable),
  ]) {
    test(
      '${failure.runtimeType} before a probe does not blame a shared route',
      () {
        final failed = _project(
          VaultFlowState(keyServer: .offline, tor: ready, failure: failure),
        );
        expect(failed.pose, BullConnectionPose.failed);
        expect(failed.route, BullConnectionRoute.neutral);
        expect(failed.tor, isNull);
        expect(failed.server, isNull);
      },
    );
  }

  test(
    'retry, new route and restart cannot reuse proof from the last attempt',
    () {
      final first = _watch(_snowflake);
      final evidence = observeRecoverBullConnection(
        noConnectionEvidence,
        null,
        first,
      );
      final probing = VaultFlowState(
        keyServer: .connecting,
        tor: _snowflake,
        keyServerDeadline: DateTime(2026),
      );
      final route = observeRecoverBullConnection(evidence, first, probing);
      expect(route.probed, isTrue);
      expect(route.transport, TorTransport.snowflake);
      const failed = VaultFlowState(keyServer: .offline, tor: _snowflake);
      final retrying = observeRecoverBullConnection(route, failed, first);
      expect(retrying, noConnectionEvidence);
      expect(
        _project(first, before: failed, evidence: route).route,
        BullConnectionRoute.neutral,
      );
      expect(
        _project(failed, before: first, evidence: retrying).server,
        isNull,
      );
    },
  );

  test(
    'retry does not redisplay an unchanged diagnostic from the old attempt',
    () {
      final tor = _diagnostic(.filtering);
      final first = _watch(tor);
      final evidence = observeRecoverBullConnection(
        noConnectionEvidence,
        null,
        first,
      );
      expect(evidence.diagnostic, TorDiagnostic.filtering);
      final failed = VaultFlowState(keyServer: .offline, tor: tor);
      final next = _project(first, before: failed, evidence: evidence);
      expect(next.filterPlate, isFalse);
      expect(next.blockage, isNull);
      expect(next.tor, BullConnectionStepState.active);
    },
  );

  test('a superseding attempt on the same status forgets the dead one', () {
    final first = VaultFlowState(
      keyServer: .connecting,
      tor: _direct,
      keyServerAttempt: 1,
    );
    final evidence = observeRecoverBullConnection(
      noConnectionEvidence,
      null,
      first,
    );
    expect(evidence.transport, TorTransport.direct);
    const second = VaultFlowState(keyServer: .connecting, keyServerAttempt: 2);
    expect(
      observeRecoverBullConnection(evidence, first, second),
      noConnectionEvidence,
    );
  });
}
