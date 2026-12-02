import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_state.dart';

import '../support/fakes.dart';

/// A port whose first opening never answers until the test releases it. A
/// later opening answers at once, so a test can end a session still waiting on
/// the first and watch the next one start.
final class _SuspendedOpenRepository implements LegacyRescueRepository {
  final Completer<Result<LegacyRescueAdmission, LegacyRescueFailure>> pending =
      Completer<Result<LegacyRescueAdmission, LegacyRescueFailure>>();

  int openCalls = 0;
  int revealCalls = 0;
  int closeCalls = 0;

  @override
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> open() {
    openCalls++;
    if (openCalls == 1) return pending.future;
    return Future.value(Ok(legacyRescueReady(pinRequired: true)));
  }

  @override
  Future<Result<List<LegacyRescuePhrase>, LegacyRescueFailure>> reveal(
    String pin,
  ) async {
    revealCalls++;
    return Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]);
  }

  @override
  Future<Result<void, LegacyRescueFailure>> close() async {
    closeCalls++;
    return const Ok(null);
  }
}

void main() {
  test('a PIN-protected store waits on the gate and reveals nothing', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);

    await cubit.start();

    expect(cubit.state.stage, LegacyRescueStage.pinGate);
    expect(cubit.state.pinRequired, isTrue);
    expect(cubit.state.pinFailure, isNull);
    expect(cubit.state.phrases, isEmpty);
    expect(port.revealCalls, 0, reason: 'no phrase before the PIN');
  });

  test('a store with no PIN is revealed with an empty one', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: false)),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);

    await cubit.start();

    expect(cubit.state.stage, LegacyRescueStage.backup);
    expect(port.pins, ['']);
    expect(cubit.state.phrases, hasLength(1));
  });

  test('a blocked store is terminal and its session ends', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => const Ok(LegacyRescueBlocked()),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);

    await cubit.start();

    expect(cubit.state.stage, LegacyRescueStage.terminal);
    expect(cubit.state.phrases, isEmpty);
    expect(port.closeCalls, 1);
  });

  test('an unreadable store is terminal, not a restore offer', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => const Err(LegacyRescueStoreUnreadableFailure()),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);

    await cubit.start();

    expect(cubit.state.stage, LegacyRescueStage.terminal);
    expect(port.closeCalls, 1);
  });

  test('a cooldown from the store is shown on the gate', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(
        legacyRescueReady(
          pinRequired: true,
          pinLockout: const Duration(seconds: 90),
        ),
      ),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);

    await cubit.start();

    expect(cubit.state.stage, LegacyRescueStage.pinGate);
    expect(
      cubit.state.pinFailure,
      isA<LegacyRescuePinLockedFailure>().having(
        (failure) => failure.remainingSeconds,
        'remainingSeconds',
        90,
      ),
    );
  });

  test('a wrong PIN stays on the gate and keeps no phrase', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      onReveal: (_) async => const Err(LegacyRescuePinRejectedFailure()),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();

    await cubit.submitPin('4321');

    expect(cubit.state.stage, LegacyRescueStage.pinGate);
    expect(cubit.state.pinFailure, isA<LegacyRescuePinRejectedFailure>());
    expect(cubit.state.pinChecking, isFalse);
    expect(cubit.state.phrases, isEmpty);
  });

  test('a locked PIN check shows the remaining cooldown, rounded up', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      onReveal: (_) async => const Err(LegacyRescuePinLockedFailure(1500)),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();

    await cubit.submitPin('4321');

    expect(
      cubit.state.pinFailure,
      isA<LegacyRescuePinLockedFailure>().having(
        (failure) => failure.remainingSeconds,
        'remainingSeconds',
        1500,
      ),
    );
  });

  test('an accepted PIN reveals the phrases once', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[
        FakeLegacyRescuePhrase(),
        FakeLegacyRescuePhrase(hasPassphrase: true),
      ]),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();

    await cubit.submitPin('4321');

    expect(cubit.state.stage, LegacyRescueStage.backup);
    expect(cubit.state.phrases, hasLength(2));
    expect(port.pins, ['4321']);
    expect(cubit.state.pinChecking, isFalse);
  });

  test('a PIN is checked before the reveal, so a second tap waits', () async {
    final pending =
        Completer<Result<List<LegacyRescuePhrase>, LegacyRescueFailure>>();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      onReveal: (_) => pending.future,
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();

    final first = cubit.submitPin('4321');
    expect(cubit.state.pinChecking, isTrue);
    await cubit.submitPin('1111');

    expect(port.revealCalls, 1, reason: 'the second tap is ignored');

    pending.complete(Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]));
    await first;
    expect(cubit.state.stage, LegacyRescueStage.backup);
  });

  test('a non-PIN reveal failure is terminal, never a partial list', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      onReveal: (_) async => const Err(LegacyRescueStoreAmbiguousFailure()),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();

    await cubit.submitPin('4321');

    expect(cubit.state.stage, LegacyRescueStage.terminal);
    expect(cubit.state.phrases, isEmpty);
    expect(port.closeCalls, 1);
  });

  test('an unavailable PIN check stays on the gate', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      onReveal: (_) async => const Err(LegacyRescuePinUnavailableFailure()),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();

    await cubit.submitPin('4321');

    expect(cubit.state.stage, LegacyRescueStage.pinGate);
    expect(cubit.state.pinFailure, isA<LegacyRescuePinUnavailableFailure>());
  });

  test('a lock ends the session and forgets the phrases', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: false)),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();
    expect(cubit.state.stage, LegacyRescueStage.backup);

    await cubit.lock();

    expect(cubit.state.stage, LegacyRescueStage.admitting);
    expect(cubit.state.phrases, isEmpty);
    expect(cubit.state.pinFailure, isNull);
    expect(port.closeCalls, 1);
    expect(cubit.state.sessionEpoch, 1);
  });

  test('a resume after a lock admits again, exactly once', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();
    await cubit.lock();

    await cubit.resume();
    await cubit.resume();

    expect(port.openCalls, 2);
    expect(cubit.state.stage, LegacyRescueStage.pinGate);
  });

  test('a lock during the admission ends that attempt', () async {
    final port = _SuspendedOpenRepository();
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);

    final starting = cubit.start();
    expect(port.openCalls, 1);

    await cubit.lock();
    expect(port.closeCalls, 1);

    port.pending.complete(Ok(legacyRescueReady(pinRequired: true)));
    await starting;

    expect(
      cubit.state.stage,
      LegacyRescueStage.admitting,
      reason: 'the answer belongs to the session the lock ended',
    );
    expect(cubit.state.phrases, isEmpty);
  });

  test(
    'a resume observed during a locked admission admits again at once',
    () async {
      final port = _SuspendedOpenRepository();
      final cubit = buildLegacyRescueCubit(rescue: port);
      addTearDown(cubit.close);

      final starting = cubit.start();
      await cubit.lock();
      await cubit.resume();

      port.pending.complete(Ok(legacyRescueReady(pinRequired: true)));
      await starting;
      await pumpEventQueue();

      expect(port.openCalls, 2);
      expect(cubit.state.stage, LegacyRescueStage.pinGate);
    },
  );

  test('a reveal that settles after a lock paints nothing', () async {
    final pending =
        Completer<Result<List<LegacyRescuePhrase>, LegacyRescueFailure>>();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      onReveal: (_) => pending.future,
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();

    final revealing = cubit.submitPin('4321');
    await cubit.lock();
    pending.complete(Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]));
    await revealing;

    expect(cubit.state.phrases, isEmpty);
    expect(cubit.state.stage, LegacyRescueStage.admitting);
  });

  test('a second start never submits a second admission', () async {
    final port = _SuspendedOpenRepository();
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);

    final first = cubit.start();
    await cubit.start();

    expect(port.openCalls, 1);
    port.pending.complete(Ok(legacyRescueReady(pinRequired: true)));
    await first;
  });

  test('the terminal state ignores a lock and a resume', () async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => const Ok(LegacyRescueBlocked()),
    );
    final cubit = buildLegacyRescueCubit(rescue: port);
    addTearDown(cubit.close);
    await cubit.start();

    await cubit.lock();
    await cubit.resume();

    expect(cubit.state.stage, LegacyRescueStage.terminal);
    expect(port.openCalls, 1);
    expect(port.closeCalls, 1);
  });

  test(
    'a failed close is swallowed: the local session is already over',
    () async {
      final port = FakeLegacyRescueRepository(
        onOpen: () async => Ok(legacyRescueReady(pinRequired: false)),
        onClose: () async => const Err(LegacyRescueUnexpectedFailure()),
      );
      final cubit = buildLegacyRescueCubit(rescue: port);
      addTearDown(cubit.close);
      await cubit.start();

      await cubit.lock();

      expect(cubit.state.phrases, isEmpty);
      expect(port.closeCalls, 1);
    },
  );
}
