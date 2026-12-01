import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:startup/testing.dart';

import 'fakes.dart';

/// The real adapter over the package's scripted transport.
///
/// These admission tests use it instead of [FakeRescuePort] because the defect
/// they cover lives in the adapter's generation: only a real revoke cancels an
/// inspection that is already suspended in the native classification.
LegacyRescueAdapter adapterOver(FakeLegacyRescueTransport transport) {
  return LegacyRescueAdapter(
    open: ({cancellation}) =>
        openLegacyRescueForTest(transport, cancellation: cancellation),
  );
}

/// The cubit over [adapter], with the labels ports scripted as usual.
LegacyRescueCubit cubitOver(
  LegacyRescueAdapter adapter, {
  FakeLabelsSnapshotPort? labelsSnapshot,
}) {
  return LegacyRescueCubit(
    inspect: InspectLegacyRescueUsecase(adapter),
    authorizePin: AuthorizeLegacyRescuePinUsecase(adapter),
    readSecret: ReadLegacyRescueSecretUsecase(adapter),
    release: ReleaseLegacyRescueUsecase(adapter),
    readLabelsSnapshot: ReadLegacyLabelsSnapshotUsecase(
      labelsSnapshot ?? FakeLabelsSnapshotPort(count: 0),
    ),
    saveLabels: SaveLegacyLabelsUsecase(FakeLabelsSavePort()),
    verifyLabels: VerifyLegacyLabelsUsecase(FakeLabelsVerifyPort()),
  );
}

Future<LegacyRescueCubit> started({
  FakeRescuePort? rescue,
  FakeLabelsSnapshotPort? labelsSnapshot,
}) async {
  final cubit = buildLegacyRescueCubit(
    rescue: rescue,
    labelsSnapshot: labelsSnapshot,
  );
  await cubit.start();
  return cubit;
}

Future<void> openEveryWallet(LegacyRescueCubit cubit) async {
  for (final wallet in cubit.state.wallets) {
    final result = await cubit.readWalletSecret(wallet.wallet);
    expect(result, isA<Ok<LegacyRescueSecret, LegacyRescueFailure>>());
    cubit.markWalletOpened(wallet.id);
  }
}

/// The rescue card for [id], failing the test when the state holds none.
LegacyRescueWalletState walletOf(LegacyRescueCubit cubit, String id) {
  final wallet = cubit.state.walletById(id);
  if (wallet == null) fail('wallet $id is missing from the rescue state');
  return wallet;
}

void main() {
  group('historical PIN', () {
    test(
      'a wrong PIN keeps the gate and a correct one opens the backup',
      () async {
        final rescue = FakeRescuePort(
          pinRequired: true,
          onAuthorize: (pin) async => pin == '1234'
              ? const Ok(null)
              : const Err(LegacyRescuePinRejectedFailure()),
        );
        final cubit = await started(
          rescue: rescue,
          labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
        );
        addTearDown(cubit.close);

        expect(cubit.state.stage, LegacyRescueStage.pinGate);

        await cubit.submitPin('0000');
        expect(cubit.state.stage, LegacyRescueStage.pinGate);
        expect(cubit.state.pinFailure, isA<LegacyRescuePinRejectedFailure>());
        expect(rescue.lastPin, '0000');

        await cubit.submitPin('1234');
        expect(cubit.state.stage, LegacyRescueStage.backup);
        expect(cubit.state.pinFailure, isNull);
        expect(cubit.state.labelCount, 0);
      },
    );

    test('a locked budget reports the native cooldown', () async {
      final rescue = FakeRescuePort(
        pinRequired: true,
        onAuthorize: (_) async => const Err(LegacyRescuePinLockedFailure(42)),
      );
      final cubit = await started(rescue: rescue);
      addTearDown(cubit.close);

      await cubit.submitPin('1234');

      final failure = cubit.state.pinFailure;
      expect(failure, isA<LegacyRescuePinLockedFailure>());
      if (failure is! LegacyRescuePinLockedFailure) {
        fail('the PIN failure was not the locked one');
      }
      expect(failure.remainingSeconds, 42);
      expect(cubit.state.stage, LegacyRescueStage.pinGate);
    });
  });

  group('delayed results', () {
    test('a PIN accepted after locking cannot unlock the screen', () async {
      final pending = Completer<Result<void, LegacyRescueFailure>>();
      final rescue = FakeRescuePort(
        pinRequired: true,
        onAuthorize: (_) => pending.future,
      );
      final cubit = await started(rescue: rescue);
      addTearDown(cubit.close);

      final submit = cubit.submitPin('1234');
      await cubit.lock();
      pending.complete(const Ok(null));
      await submit;

      expect(cubit.state.stage, LegacyRescueStage.pinGate);
      expect(cubit.state.pinFailure, isNull);
      expect(cubit.state.wallets.every((wallet) => !wallet.isOpened), isTrue);
    });

    test('a reveal started before a lock never reaches the adapter', () async {
      final rescue = FakeRescuePort();
      final cubit = await started(
        rescue: rescue,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
      );
      addTearDown(cubit.close);

      // The card captures the session it was built in and then waits on
      // capture protection; the lock lands during that wait.
      final epoch = cubit.sessionEpoch;
      await cubit.lock();

      final result = await cubit.readWalletSecret(
        const LegacyRescueWalletRef('w1'),
        expectedEpoch: epoch,
      );

      expect(
        result,
        isA<Err<LegacyRescueSecret, LegacyRescueFailure>>(),
        reason: 'the reveal belongs to the session that just ended',
      );
      expect(
        rescue.readCalls,
        0,
        reason: 'the adapter is never asked to reopen, authorize or read',
      );
    });
  });

  group('admission', () {
    test('an unreadable store is terminal without any inventory', () async {
      final cubit = await started(
        rescue: FakeRescuePort(
          onInspect: () async =>
              const Err(LegacyRescueStoreUnreadableFailure()),
        ),
      );
      addTearDown(cubit.close);

      expect(cubit.state.stage, LegacyRescueStage.terminal);
      expect(cubit.state.terminal, LegacyRescueTerminal.unreadable);
      expect(cubit.state.wallets, isEmpty);
    });

    test('an ambiguous store is terminal and distinct', () async {
      final cubit = await started(
        rescue: FakeRescuePort(
          onInspect: () async => Ok(
            const LegacyRescueBlocked(LegacyRescueBlockedCause.storeAmbiguous),
          ),
        ),
      );
      addTearDown(cubit.close);

      expect(cubit.state.terminal, LegacyRescueTerminal.ambiguous);
    });

    test('a not-applicable store fails closed instead of restoring', () async {
      final cubit = await started(
        rescue: FakeRescuePort(
          onInspect: () async => Ok(
            const LegacyRescueNotApplicable(
              LegacyRescueNotApplicableReason.freshInstall,
            ),
          ),
        ),
      );
      addTearDown(cubit.close);

      expect(cubit.state.stage, LegacyRescueStage.terminal);
      expect(cubit.state.terminal, LegacyRescueTerminal.ambiguous);
    });
  });

  group('per-wallet reads', () {
    test(
      'one unreadable wallet blocks the attestation but not the other',
      () async {
        final rescue = FakeRescuePort(
          onRead: (wallet) async => wallet.id == 'w1'
              ? const Err(LegacyRescueSecretUnreadableFailure())
              : Ok(FakeLegacyRescueSecret(wallet.id)),
        );
        final cubit = await started(
          rescue: rescue,
          labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
        );
        addTearDown(cubit.close);

        final _ = await cubit.readWalletSecret(
          const LegacyRescueWalletRef('w1'),
        );
        final _ = await cubit.readWalletSecret(
          const LegacyRescueWalletRef('w2'),
        );
        cubit.markWalletOpened('w2');

        expect(walletOf(cubit, 'w1').isUnreadable, isTrue);
        expect(walletOf(cubit, 'w2').isOpened, isTrue);
        expect(cubit.state.attestationAvailable, isFalse);
        expect(cubit.state.anyWalletUnreadable, isTrue);

        cubit.setAttested(true);
        expect(cubit.state.attested, isFalse);
        expect(cubit.state.nextStepsUnlocked, isFalse);
      },
    );

    test(
      'a raw-bytes wallet keeps every view but never unlocks the final steps',
      () async {
        final rescue = FakeRescuePort(
          onRead: (wallet) async => Ok(
            FakeLegacyRescueSecret(
              wallet.id,
              recovery: wallet.id == 'w2'
                  ? LegacyRescueRecoveryKind.bytesOnly
                  : LegacyRescueRecoveryKind.mnemonic,
            ),
          ),
        );
        final cubit = await started(
          rescue: rescue,
          labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
        );
        addTearDown(cubit.close);

        await openEveryWallet(cubit);

        expect(cubit.state.anyBytesOnlyWallet, isTrue);
        expect(
          cubit.state.wallets
              .singleWhere((wallet) => wallet.id == 'w2')
              .isBytesOnly,
          isTrue,
        );
        expect(cubit.state.labelsSatisfied, isTrue);
        expect(cubit.state.allExpectedWalletsOpened, isTrue);
        expect(
          cubit.state.attestationAvailable,
          isFalse,
          reason: 'raw seed bytes have no verified restore path in this app',
        );

        cubit.setAttested(true);
        expect(cubit.state.attested, isFalse);
        expect(cubit.state.nextStepsUnlocked, isFalse);
      },
    );

    test(
      'a successful retry makes the wallet readable again, still closed',
      () async {
        var readable = false;
        final rescue = FakeRescuePort(
          onRead: (wallet) async => readable
              ? Ok(FakeLegacyRescueSecret(wallet.id))
              : const Err(LegacyRescueSecretUnreadableFailure()),
        );
        final cubit = await started(rescue: rescue);
        addTearDown(cubit.close);

        final _ = await cubit.readWalletSecret(
          const LegacyRescueWalletRef('w1'),
        );
        expect(walletOf(cubit, 'w1').isUnreadable, isTrue);

        readable = true;
        final _ = await cubit.readWalletSecret(
          const LegacyRescueWalletRef('w1'),
        );

        final wallet = walletOf(cubit, 'w1');
        expect(wallet.isUnreadable, isFalse);
        expect(wallet.isOpened, isFalse);
      },
    );
  });

  group('labels across a lifecycle change', () {
    test(
      'a save interrupted by a lock still counts after reauthorization',
      () async {
        final pendingSave = Completer<Result<void, LegacyRescueFailure>>();
        final save = FakeLabelsSavePort(save: pendingSave.future);
        final cubit = buildLegacyRescueCubit(
          rescue: FakeRescuePort(pinRequired: true),
          labelsSnapshot: FakeLabelsSnapshotPort(count: 3),
          labelsSave: save,
        );
        addTearDown(cubit.close);
        await cubit.start();
        await cubit.submitPin('1234');
        expect(cubit.state.stage, LegacyRescueStage.backup);

        // The file picker backgrounds the app while the save is running.
        final saving = cubit.saveLabels();
        expect(cubit.state.labelsSaving, isTrue);
        await cubit.lock();
        expect(cubit.state.stage, LegacyRescueStage.pinGate);

        pendingSave.complete(const Ok(null));
        await saving;

        // Labels are session-independent: the completed proof is kept.
        expect(cubit.state.labelsSaved, isTrue);
        expect(cubit.state.labelsSaving, isFalse);

        await cubit.submitPin('1234');
        expect(cubit.state.labelsSaved, isTrue);

        await openEveryWallet(cubit);
        cubit.setAttested(true);
        await cubit.verifyLabels();

        expect(cubit.state.labelsVerified, isTrue);
        expect(cubit.state.labelsFailure, isNull);
        expect(cubit.state.nextStepsUnlocked, isTrue);
      },
    );

    test(
      'a verify interrupted by a lock cannot restore the earlier proof',
      () async {
        final verify = FakeLabelsVerifyPort();
        final cubit = buildLegacyRescueCubit(
          rescue: FakeRescuePort(pinRequired: true),
          labelsSnapshot: FakeLabelsSnapshotPort(count: 3),
          labelsVerify: verify,
        );
        addTearDown(cubit.close);
        await cubit.start();
        await cubit.submitPin('1234');
        await openEveryWallet(cubit);
        cubit.setAttested(true);
        await cubit.saveLabels();
        await cubit.verifyLabels();
        expect(cubit.state.labelsVerified, isTrue);

        // A second verification invalidates the proof at operation start, then
        // the picker backgrounds the app and the readback is wrong.
        final pending = Completer<Result<void, LegacyRescueFailure>>();
        verify.onVerify = pending.future;
        final verifying = cubit.verifyLabels();
        expect(cubit.state.labelsVerified, isFalse);
        await cubit.lock();
        expect(cubit.state.labelsVerified, isFalse);

        pending.complete(const Err(LegacyRescueLabelsWrongFileFailure()));
        await verifying;

        expect(cubit.state.labelsVerified, isFalse);
        expect(cubit.state.labelsSaved, isTrue);
        expect(
          cubit.state.labelsFailure,
          isA<LegacyRescueLabelsWrongFileFailure>(),
        );

        await cubit.submitPin('1234');
        expect(cubit.state.labelsVerified, isFalse);
        // The recapture saw the same bytes, so the reason for the failed
        // readback still applies; only the proof is gone.
        expect(
          cubit.state.labelsFailure,
          isA<LegacyRescueLabelsWrongFileFailure>(),
        );
        expect(cubit.state.labelsSaved, isTrue);
      },
    );

    test(
      'a changed revision replaces a file reason with the outdated state',
      () async {
        final snapshot = FakeLabelsSnapshotPort(count: 3, revision: 1);
        final verify = FakeLabelsVerifyPort(
          verify: Future.value(const Err(LegacyRescueLabelsWrongFileFailure())),
        );
        final cubit = buildLegacyRescueCubit(
          rescue: FakeRescuePort(pinRequired: true),
          labelsSnapshot: snapshot,
          labelsVerify: verify,
        );
        addTearDown(cubit.close);
        await cubit.start();
        await cubit.submitPin('1234');
        await openEveryWallet(cubit);
        cubit.setAttested(true);
        await cubit.saveLabels();
        await cubit.verifyLabels();
        expect(
          cubit.state.labelsFailure,
          isA<LegacyRescueLabelsWrongFileFailure>(),
        );

        // Different validated bytes: the previous reason described another
        // snapshot and cannot stay on screen as if it applied to this one.
        snapshot.onCapture = Future.value(
          const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 2)),
        );
        await cubit.lock();
        await cubit.submitPin('1234');

        expect(cubit.state.labelsRevision, 2);
        expect(
          cubit.state.labelsFailure,
          isA<LegacyRescueLabelsOutdatedFailure>(),
        );
        expect(cubit.state.labelsSaved, isFalse);
        expect(cubit.state.labelsVerified, isFalse);
      },
    );

    test('a new save clears the proof even when it is cancelled', () async {
      final save = FakeLabelsSavePort();
      final cubit = buildLegacyRescueCubit(
        rescue: FakeRescuePort(pinRequired: true),
        labelsSnapshot: FakeLabelsSnapshotPort(count: 3),
        labelsSave: save,
      );
      addTearDown(cubit.close);
      await cubit.start();
      await cubit.submitPin('1234');
      await openEveryWallet(cubit);
      cubit.setAttested(true);
      await cubit.saveLabels();
      await cubit.verifyLabels();
      expect(cubit.state.labelsVerified, isTrue);

      final pending = Completer<Result<void, LegacyRescueFailure>>();
      save.onSave = pending.future;
      final saving = cubit.saveLabels();
      // The package invalidates its internal proof when the save starts.
      expect(cubit.state.labelsSaved, isFalse);
      expect(cubit.state.labelsVerified, isFalse);

      await cubit.lock();
      pending.complete(const Err(LegacyRescueLabelsSaveCancelledFailure()));
      await saving;

      expect(cubit.state.labelsSaved, isFalse);
      expect(cubit.state.labelsVerified, isFalse);
      expect(
        cubit.state.labelsFailure,
        isA<LegacyRescueLabelsSaveCancelledFailure>(),
      );
    });

    test('a verified readback of an earlier revision cannot unlock the '
        'instructions after reauthorization', () async {
      final snapshot = FakeLabelsSnapshotPort(count: 3, revision: 1);
      final cubit = buildLegacyRescueCubit(
        rescue: FakeRescuePort(pinRequired: true),
        labelsSnapshot: snapshot,
      );
      addTearDown(cubit.close);
      await cubit.start();
      await cubit.submitPin('1234');
      await openEveryWallet(cubit);
      cubit.setAttested(true);
      await cubit.saveLabels();
      await cubit.verifyLabels();
      expect(cubit.state.labelsVerified, isTrue);
      expect(cubit.state.nextStepsUnlocked, isTrue);

      // The store changed while the app was locked: reauthorization captures
      // different validated bytes under a new opaque revision.
      snapshot.onCapture = Future.value(
        const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 2)),
      );
      await cubit.lock();
      await cubit.submitPin('1234');

      expect(cubit.state.labelsRevision, 2);
      expect(cubit.state.labelsSaved, isFalse);
      expect(cubit.state.labelsVerified, isFalse);
      expect(
        cubit.state.labelsFailure,
        isA<LegacyRescueLabelsOutdatedFailure>(),
      );

      await openEveryWallet(cubit);
      cubit.setAttested(true);
      expect(
        cubit.state.nextStepsUnlocked,
        isFalse,
        reason: 'a proof for revision 1 must not unlock revision 2',
      );
    });

    test('a verify result for the previous revision cannot approve the new '
        'snapshot', () async {
      final snapshot = FakeLabelsSnapshotPort(count: 3, revision: 1);
      final verify = FakeLabelsVerifyPort();
      final cubit = buildLegacyRescueCubit(
        rescue: FakeRescuePort(pinRequired: true),
        labelsSnapshot: snapshot,
        labelsVerify: verify,
      );
      addTearDown(cubit.close);
      await cubit.start();
      await cubit.submitPin('1234');
      await openEveryWallet(cubit);
      cubit.setAttested(true);
      await cubit.saveLabels();

      final pending = Completer<Result<void, LegacyRescueFailure>>();
      verify.onVerify = pending.future;
      final verifying = cubit.verifyLabels();
      await cubit.lock();
      snapshot.onCapture = Future.value(
        const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 2)),
      );
      await cubit.submitPin('1234');

      pending.complete(const Ok(null));
      await verifying;

      expect(cubit.state.labelsRevision, 2);
      expect(cubit.state.labelsVerified, isFalse);
      expect(
        cubit.state.labelsFailure,
        isA<LegacyRescueLabelsOutdatedFailure>(),
      );

      await openEveryWallet(cubit);
      cubit.setAttested(true);
      expect(cubit.state.nextStepsUnlocked, isFalse);
    });

    test('a save result for the previous revision is not recorded as proof for '
        'the new one', () async {
      final snapshot = FakeLabelsSnapshotPort(count: 3, revision: 1);
      final save = FakeLabelsSavePort();
      final cubit = buildLegacyRescueCubit(
        rescue: FakeRescuePort(pinRequired: true),
        labelsSnapshot: snapshot,
        labelsSave: save,
      );
      addTearDown(cubit.close);
      await cubit.start();
      await cubit.submitPin('1234');

      final pending = Completer<Result<void, LegacyRescueFailure>>();
      save.onSave = pending.future;
      final saving = cubit.saveLabels();
      await cubit.lock();
      snapshot.onCapture = Future.value(
        const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 2)),
      );
      await cubit.submitPin('1234');

      pending.complete(const Ok(null));
      await saving;

      expect(cubit.state.labelsRevision, 2);
      expect(cubit.state.labelsSaved, isFalse);
      expect(
        cubit.state.labelsFailure,
        isA<LegacyRescueLabelsOutdatedFailure>(),
      );
    });

    test('a stale save cannot overwrite a newer result', () async {
      final first = Completer<Result<void, LegacyRescueFailure>>();
      final second = Completer<Result<void, LegacyRescueFailure>>();
      final save = FakeLabelsSavePort(save: first.future);
      final cubit = buildLegacyRescueCubit(
        labelsSnapshot: FakeLabelsSnapshotPort(count: 3),
        labelsSave: save,
      );
      addTearDown(cubit.close);
      await cubit.start();

      final stale = cubit.saveLabels();
      await cubit.lock();
      expect(cubit.state.stage, LegacyRescueStage.backup);
      // A store without a PIN recaptures its labels on resume; this test keeps
      // the same snapshot so the earlier proof is untouched.
      await cubit.recaptureLabels();

      save.onSave = second.future;
      final current = cubit.saveLabels();
      second.complete(const Ok(null));
      await current;
      expect(cubit.state.labelsSaved, isTrue);

      // The older operation settles last and must be ignored.
      first.complete(const Err(LegacyRescueLabelsUnavailableFailure()));
      await stale;

      expect(cubit.state.labelsSaved, isTrue);
      expect(cubit.state.labelsFailure, isNull);
    });

    test(
      'a reauthorization capture that is still pending withholds the earlier '
      'proof and the next steps until it answers',
      () async {
        final snapshot = FakeLabelsSnapshotPort(count: 3, revision: 1);
        final cubit = buildLegacyRescueCubit(
          rescue: FakeRescuePort(pinRequired: true),
          labelsSnapshot: snapshot,
        );
        addTearDown(cubit.close);
        await cubit.start();
        await cubit.submitPin('1234');
        await openEveryWallet(cubit);
        cubit.setAttested(true);
        await cubit.saveLabels();
        await cubit.verifyLabels();
        expect(cubit.state.nextStepsUnlocked, isTrue);

        // The capture of the next authorization is deliberately left pending:
        // revision 1 is the last captured snapshot, but the adapter has not
        // said yet whether it is still the current one.
        final pending =
            Completer<
              Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>
            >();
        snapshot.onCapture = pending.future;
        await cubit.lock();
        expect(
          cubit.state.labelsVerified,
          isTrue,
          reason: 'locking preserves the proof until a capture replaces it',
        );

        final submit = cubit.submitPin('1234');
        await pumpEventQueue();
        expect(cubit.state.stage, LegacyRescueStage.backup);
        expect(cubit.state.labelsLoading, isTrue);

        // The session is authorized again while the snapshot is unknown: the
        // wallets can be reopened and the whole inventory attested, but a
        // proof that may belong to revision A must not unlock revision B.
        await openEveryWallet(cubit);
        cubit.setAttested(true);
        expect(cubit.state.attested, isTrue);
        expect(cubit.state.attestationAvailable, isTrue);
        expect(
          cubit.state.nextStepsUnlocked,
          isFalse,
          reason: 'a proof is unusable while a capture is in flight',
        );
        expect(cubit.state.labelsSatisfied, isFalse);

        // The capture returns the same revision: the prior proof is intact and
        // becomes usable again without another save or readback.
        pending.complete(
          const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 1)),
        );
        await submit;

        expect(cubit.state.labelsLoading, isFalse);
        expect(cubit.state.labelsVerified, isTrue);
        expect(cubit.state.attested, isTrue);
        expect(cubit.state.nextStepsUnlocked, isTrue);
      },
    );
  });

  group('store failures during a read', () {
    test('an ambiguous store ends the rescue instead of one card', () async {
      final rescue = FakeRescuePort(
        onRead: (wallet) async => wallet.id == 'w2'
            ? const Err(LegacyRescueStoreAmbiguousFailure())
            : Ok(FakeLegacyRescueSecret(wallet.id)),
      );
      final cubit = await started(
        rescue: rescue,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
      );
      addTearDown(cubit.close);

      // One card is already opened when the store itself becomes ambiguous.
      final first = walletOf(cubit, 'w1').wallet;
      final opened = await cubit.readWalletSecret(first);
      expect(opened, isA<Ok<LegacyRescueSecret, LegacyRescueFailure>>());
      cubit.markWalletOpened('w1');
      expect(walletOf(cubit, 'w1').isOpened, isTrue);

      final second = walletOf(cubit, 'w2').wallet;
      final result = await cubit.readWalletSecret(second);

      expect(result, isA<Err<LegacyRescueSecret, LegacyRescueFailure>>());
      expect(cubit.state.stage, LegacyRescueStage.terminal);
      expect(cubit.state.terminal, LegacyRescueTerminal.ambiguous);
      expect(cubit.state.wallets, isEmpty);
      expect(cubit.state.allExpectedWalletsOpened, isFalse);
      expect(cubit.state.nextStepsUnlocked, isFalse);
      expect(
        rescue.revokeCalls,
        1,
        reason: 'the native grant is revoked best effort',
      );
    });

    test(
      'an unreadable store clears the attestation of a finished backup',
      () async {
        var storeFails = false;
        final rescue = FakeRescuePort(
          onRead: (wallet) async => storeFails
              ? const Err(LegacyRescueStoreUnreadableFailure())
              : Ok(FakeLegacyRescueSecret(wallet.id)),
        );
        final cubit = await started(
          rescue: rescue,
          labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
        );
        addTearDown(cubit.close);
        await openEveryWallet(cubit);
        cubit.setAttested(true);
        expect(cubit.state.nextStepsUnlocked, isTrue);

        // Re-reading an opened wallet can still hit the store itself.
        storeFails = true;
        final reopened = walletOf(cubit, 'w2').wallet;
        final result = await cubit.readWalletSecret(reopened);

        expect(result, isA<Err<LegacyRescueSecret, LegacyRescueFailure>>());
        expect(cubit.state.stage, LegacyRescueStage.terminal);
        expect(cubit.state.terminal, LegacyRescueTerminal.unreadable);
        expect(cubit.state.attested, isFalse);
        expect(cubit.state.attestationAvailable, isFalse);
        expect(cubit.state.nextStepsUnlocked, isFalse);
        expect(rescue.revokeCalls, 1);

        // The ended session cannot be reopened by a later read either.
        final late = await cubit.readWalletSecret(reopened);
        expect(late, isA<Err<LegacyRescueSecret, LegacyRescueFailure>>());
        expect(cubit.state.stage, LegacyRescueStage.terminal);
        cubit.markWalletOpened('w1');
        expect(cubit.state.allExpectedWalletsOpened, isFalse);
        expect(cubit.state.nextStepsUnlocked, isFalse);
      },
    );

    test('one unreadable entry stays bounded to its card', () async {
      final rescue = FakeRescuePort(
        onRead: (wallet) async => wallet.id == 'w1'
            ? const Err(LegacyRescueSecretUnreadableFailure())
            : Ok(FakeLegacyRescueSecret(wallet.id)),
      );
      final cubit = await started(
        rescue: rescue,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
      );
      addTearDown(cubit.close);

      final first = walletOf(cubit, 'w1').wallet;
      final result = await cubit.readWalletSecret(first);

      expect(result, isA<Err<LegacyRescueSecret, LegacyRescueFailure>>());
      expect(cubit.state.stage, LegacyRescueStage.backup);
      expect(walletOf(cubit, 'w1').isUnreadable, isTrue);
      expect(walletOf(cubit, 'w2').isUnreadable, isFalse);
      expect(rescue.revokeCalls, 0);
    });
  });

  group('per-entry readability', () {
    test(
      'an entry the adapter reports unreadable never becomes openable',
      () async {
        final rescue = FakeRescuePort(
          onInspect: () async =>
              Ok(legacyRescueReady(unreadable: const {'w1'})),
        );
        final cubit = await started(
          rescue: rescue,
          labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
        );
        addTearDown(cubit.close);

        expect(cubit.state.stage, LegacyRescueStage.backup);
        expect(walletOf(cubit, 'w1').isUnreadable, isTrue);
        expect(walletOf(cubit, 'w2').isUnreadable, isFalse);
        expect(rescue.readCalls, 0, reason: 'an unreadable entry is not read');

        // Only the readable wallet can be opened; the unreadable one keeps its
        // card and its support action.
        final readable = walletOf(cubit, 'w2');
        final _ = await cubit.readWalletSecret(readable.wallet);
        cubit.markWalletOpened('w2');
        expect(walletOf(cubit, 'w2').isOpened, isTrue);
        expect(cubit.state.allExpectedWalletsOpened, isFalse);
        cubit.setAttested(true);
        expect(cubit.state.attested, isFalse);
        expect(cubit.state.nextStepsUnlocked, isFalse);
      },
    );

    test(
      'a re-inspection that cannot read an entry closes the next steps',
      () async {
        final rescue = FakeRescuePort();
        final cubit = await started(
          rescue: rescue,
          labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
        );
        addTearDown(cubit.close);
        await openEveryWallet(cubit);
        cubit.setAttested(true);
        expect(cubit.state.nextStepsUnlocked, isTrue);

        // Same wallet ids, one entry the native reader can no longer decode.
        rescue.onInspect = () async =>
            Ok(legacyRescueReady(unreadable: const {'w1'}));
        await cubit.checkStorageAgain();

        expect(walletOf(cubit, 'w1').isUnreadable, isTrue);
        expect(cubit.state.attested, isTrue);
        expect(cubit.state.attestationAvailable, isFalse);
        expect(cubit.state.nextStepsUnlocked, isFalse);
      },
    );

    test(
      'an entry that becomes readable again is closed, not opened',
      () async {
        final rescue = FakeRescuePort(
          onInspect: () async =>
              Ok(legacyRescueReady(unreadable: const {'w1'})),
        );
        final cubit = await started(rescue: rescue);
        addTearDown(cubit.close);

        rescue.onInspect = () async => Ok(legacyRescueReady());
        await cubit.checkStorageAgain();

        final wallet = walletOf(cubit, 'w1');
        expect(wallet.isUnreadable, isFalse);
        expect(wallet.isOpened, isFalse);
      },
    );
  });

  group('labels', () {
    test(
      'a snapshot that cannot be read is bounded to the labels section',
      () async {
        final rescue = FakeRescuePort();
        final cubit = await started(
          rescue: rescue,
          labelsSnapshot: FakeLabelsSnapshotPort(
            capture: Future.value(
              const Err(LegacyRescueLabelsSnapshotUnavailableFailure()),
            ),
          ),
        );
        addTearDown(cubit.close);

        expect(cubit.state.stage, LegacyRescueStage.backup);
        expect(cubit.state.labelCount, isNull);
        expect(
          cubit.state.labelsFailure,
          isA<LegacyRescueLabelsSnapshotUnavailableFailure>(),
        );

        await openEveryWallet(cubit);
        cubit.setAttested(true);
        expect(cubit.state.attested, isTrue);
        expect(cubit.state.nextStepsUnlocked, isFalse);
      },
    );

    test('zero labels satisfy the gate without a file', () async {
      final cubit = await started(
        labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
      );
      addTearDown(cubit.close);

      await openEveryWallet(cubit);
      cubit.setAttested(true);

      expect(cubit.state.labelsSatisfied, isTrue);
      expect(cubit.state.nextStepsUnlocked, isTrue);
    });

    test('only an exact readback satisfies a non-zero labels store', () async {
      final save = FakeLabelsSavePort();
      final verify = FakeLabelsVerifyPort(
        verify: Future.value(const Err(LegacyRescueLabelsPartialFileFailure())),
      );
      final cubit = buildLegacyRescueCubit(
        labelsSave: save,
        labelsVerify: verify,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 3),
      );
      addTearDown(cubit.close);
      await cubit.start();
      await openEveryWallet(cubit);
      cubit.setAttested(true);

      await cubit.saveLabels();
      expect(cubit.state.labelsSaved, isTrue);
      expect(cubit.state.labelsVerified, isFalse);
      expect(cubit.state.nextStepsUnlocked, isFalse);

      await cubit.verifyLabels();
      expect(cubit.state.labelsVerified, isFalse);
      expect(
        cubit.state.labelsFailure,
        isA<LegacyRescueLabelsPartialFileFailure>(),
      );
      expect(
        cubit.state.attested,
        isTrue,
        reason: 'labels never erase seed attestation',
      );
      expect(cubit.state.nextStepsUnlocked, isFalse);

      verify.onVerify = Future.value(const Ok(null));
      await cubit.verifyLabels();
      expect(cubit.state.labelsVerified, isTrue);
      expect(cubit.state.nextStepsUnlocked, isTrue);
    });

    test('changed labels make an earlier verification outdated', () async {
      final snapshot = FakeLabelsSnapshotPort(count: 3);
      final cubit = buildLegacyRescueCubit(labelsSnapshot: snapshot);
      addTearDown(cubit.close);
      await cubit.start();
      await openEveryWallet(cubit);
      cubit.setAttested(true);
      await cubit.saveLabels();
      await cubit.verifyLabels();
      expect(cubit.state.nextStepsUnlocked, isTrue);

      snapshot.onCapture = Future.value(
        const Ok(LegacyLabelsSnapshotStatus(count: 4, revision: 2)),
      );
      await cubit.checkStorageAgain();

      expect(cubit.state.labelCount, 4);
      expect(cubit.state.labelsVerified, isFalse);
      expect(
        cubit.state.labelsFailure,
        isA<LegacyRescueLabelsOutdatedFailure>(),
      );
      expect(cubit.state.attested, isTrue);
      expect(cubit.state.nextStepsUnlocked, isFalse);
    });

    test(
      'a same-count snapshot with a new revision invalidates the readback',
      () async {
        final snapshot = FakeLabelsSnapshotPort(count: 3, revision: 1);
        final cubit = buildLegacyRescueCubit(labelsSnapshot: snapshot);
        addTearDown(cubit.close);
        await cubit.start();
        await openEveryWallet(cubit);
        cubit.setAttested(true);
        await cubit.saveLabels();
        await cubit.verifyLabels();
        expect(cubit.state.nextStepsUnlocked, isTrue);
        expect(cubit.state.labelsRevision, 1);

        // The count is identical, but the adapter captured different validated
        // bytes and bumped its opaque revision.
        snapshot.onCapture = Future.value(
          const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 2)),
        );
        await cubit.checkStorageAgain();

        expect(cubit.state.labelCount, 3);
        expect(cubit.state.labelsRevision, 2);
        expect(cubit.state.labelsVerified, isFalse);
        expect(cubit.state.labelsSaved, isFalse);
        expect(
          cubit.state.labelsFailure,
          isA<LegacyRescueLabelsOutdatedFailure>(),
        );
        expect(cubit.state.attested, isTrue);
        expect(cubit.state.nextStepsUnlocked, isFalse);
      },
    );

    test(
      'unchanged labels keep a verified readback across a recheck',
      () async {
        final cubit = buildLegacyRescueCubit(
          labelsSnapshot: FakeLabelsSnapshotPort(count: 3),
        );
        addTearDown(cubit.close);
        await cubit.start();
        await openEveryWallet(cubit);
        cubit.setAttested(true);
        await cubit.saveLabels();
        await cubit.verifyLabels();

        await cubit.checkStorageAgain();

        expect(cubit.state.labelsVerified, isTrue);
        expect(cubit.state.labelsRevision, 1);
        expect(cubit.state.labelsFailure, isNull);
        expect(cubit.state.nextStepsUnlocked, isTrue);
      },
    );

    test('a cancelled save is retryable and never counts as saved', () async {
      final save = FakeLabelsSavePort(
        save: Future.value(const Err(LegacyRescueLabelsSaveCancelledFailure())),
      );
      final cubit = buildLegacyRescueCubit(
        labelsSave: save,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 3),
      );
      addTearDown(cubit.close);
      await cubit.start();

      await cubit.saveLabels();
      expect(cubit.state.labelsSaved, isFalse);
      expect(cubit.state.nextStepsUnlocked, isFalse);
      expect(
        cubit.state.labelsFailure,
        isA<LegacyRescueLabelsSaveCancelledFailure>(),
      );

      save.onSave = Future.value(const Ok(null));
      await cubit.saveLabels();
      expect(cubit.state.labelsSaved, isTrue);
      expect(cubit.state.labelsFailure, isNull);
    });

    test('verification cannot run before a save', () async {
      final verify = FakeLabelsVerifyPort();
      final cubit = buildLegacyRescueCubit(
        labelsVerify: verify,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 3),
      );
      addTearDown(cubit.close);
      await cubit.start();

      await cubit.verifyLabels();
      expect(verify.calls, 0);
      expect(cubit.state.labelsVerified, isFalse);
    });
  });

  group('session boundary', () {
    test('backgrounding clears opened wallets and the attestation', () async {
      final rescue = FakeRescuePort(pinRequired: true);
      final cubit = await started(
        rescue: rescue,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
      );
      addTearDown(cubit.close);
      await cubit.submitPin('1234');
      await openEveryWallet(cubit);
      cubit.setAttested(true);
      expect(cubit.state.nextStepsUnlocked, isTrue);

      await cubit.lock();

      expect(cubit.state.stage, LegacyRescueStage.pinGate);
      expect(cubit.state.attested, isFalse);
      expect(cubit.state.wallets.every((wallet) => !wallet.isOpened), isTrue);
      expect(cubit.state.nextStepsUnlocked, isFalse);
      expect(rescue.revokeCalls, 1);
    });

    test(
      'a store without a PIN returns to the sealed backup after locking',
      () async {
        final cubit = await started(
          labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
        );
        addTearDown(cubit.close);
        await openEveryWallet(cubit);
        cubit.setAttested(true);

        await cubit.lock();

        expect(cubit.state.stage, LegacyRescueStage.backup);
        expect(cubit.state.attested, isFalse);
        expect(cubit.state.wallets.every((wallet) => !wallet.isOpened), isTrue);
      },
    );

    test(
      'locking keeps a verified labels readback but clears the attestation',
      () async {
        final cubit = buildLegacyRescueCubit(
          labelsSnapshot: FakeLabelsSnapshotPort(count: 3),
        );
        addTearDown(cubit.close);
        await cubit.start();
        await openEveryWallet(cubit);
        cubit.setAttested(true);
        await cubit.saveLabels();
        await cubit.verifyLabels();
        expect(cubit.state.nextStepsUnlocked, isTrue);

        await cubit.lock();

        // The snapshot is captured again on resume before any proof counts.
        expect(cubit.state.labelsLoading, isTrue);
        expect(cubit.state.labelsSatisfied, isFalse);
        await cubit.recaptureLabels();

        expect(cubit.state.labelsVerified, isTrue);
        expect(cubit.state.attested, isFalse);
        expect(cubit.state.nextStepsUnlocked, isFalse);
      },
    );

    test('a recheck landing after locking is ignored', () async {
      final rescue = FakeRescuePort();
      final cubit = await started(
        rescue: rescue,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
      );
      addTearDown(cubit.close);

      final pending =
          Completer<Result<LegacyRescueAdmission, LegacyRescueFailure>>();
      rescue.onInspect = () => pending.future;
      final recheck = cubit.checkStorageAgain();
      await cubit.lock();
      pending.complete(
        Ok(const LegacyRescueBlocked(LegacyRescueBlockedCause.storeAmbiguous)),
      );
      await recheck;

      expect(cubit.state.stage, LegacyRescueStage.backup);
      expect(cubit.state.terminal, isNull);
    });

    test(
      'a temporary re-inspection error ends the session and revokes the grant',
      () async {
        var failInspection = false;
        final rescue = FakeRescuePort(
          pinRequired: true,
          onInspect: () => Future.value(
            failInspection
                ? const Err(LegacyRescueStoreUnreadableFailure())
                : Ok(legacyRescueReady(pinRequired: true)),
          ),
          onAuthorize: (pin) async => pin == '1234'
              ? const Ok(null)
              : const Err(LegacyRescuePinRejectedFailure()),
        );
        final cubit = await started(rescue: rescue);
        addTearDown(cubit.close);
        await cubit.submitPin('1234');
        expect(cubit.state.stage, LegacyRescueStage.backup);

        // "Check storage again" fails temporarily: the screen is terminal, so
        // the authorized session must not outlive it.
        failInspection = true;
        await cubit.checkStorageAgain();
        expect(cubit.state.stage, LegacyRescueStage.terminal);
        expect(
          rescue.revokeCalls,
          1,
          reason: 'the terminal transition ends the authorized session',
        );

        // The next inspection succeeds: the gate comes back and the entered
        // PIN is really compared instead of reusing the old authorization.
        failInspection = false;
        await cubit.checkStorageAgain();
        expect(cubit.state.stage, LegacyRescueStage.pinGate);

        await cubit.submitPin('9999');

        expect(rescue.lastPin, '9999');
        expect(
          cubit.state.stage,
          LegacyRescueStage.pinGate,
          reason: 'a wrong PIN must not reopen the backup view',
        );
        expect(cubit.state.pinFailure, isA<LegacyRescuePinRejectedFailure>());
      },
    );

    test('a store without a PIN recaptures the labels before unlocking the '
        'next steps again', () async {
      final snapshot = FakeLabelsSnapshotPort(count: 0, revision: 1);
      final cubit = buildLegacyRescueCubit(labelsSnapshot: snapshot);
      addTearDown(cubit.close);
      await cubit.start();
      await openEveryWallet(cubit);
      cubit.setAttested(true);
      expect(cubit.state.nextStepsUnlocked, isTrue);

      // The labels source changed while the app was backgrounded. The old
      // zero count and its proof are not evidence for the resumed session.
      final pending =
          Completer<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>>();
      snapshot.onCapture = pending.future;
      await cubit.lock();

      expect(cubit.state.stage, LegacyRescueStage.backup);
      expect(cubit.state.labelsLoading, isTrue);
      expect(cubit.state.labelsSatisfied, isFalse);
      expect(cubit.state.nextStepsUnlocked, isFalse);

      // Re-attesting the reopened wallets does not unlock the instructions:
      // the snapshot is still unknown.
      await openEveryWallet(cubit);
      cubit.setAttested(true);
      expect(cubit.state.nextStepsUnlocked, isFalse);

      final resume = cubit.recaptureLabels();
      await pumpEventQueue();
      expect(snapshot.calls, 2, reason: 'the resumed session captures again');

      pending.complete(
        const Ok(LegacyLabelsSnapshotStatus(count: 2, revision: 2)),
      );
      await resume;

      expect(cubit.state.labelCount, 2);
      expect(cubit.state.labelsRevision, 2);
      expect(cubit.state.labelsVerified, isFalse);
      expect(cubit.state.labelsSatisfied, isFalse);
      expect(cubit.state.nextStepsUnlocked, isFalse);
    });

    test('a file reason survives the resume recapture of the same bytes', () async {
      final snapshot = FakeLabelsSnapshotPort(count: 3, revision: 1);
      final verify = FakeLabelsVerifyPort(
        verify: Future.value(const Err(LegacyRescueLabelsWrongFileFailure())),
      );
      final cubit = buildLegacyRescueCubit(
        labelsSnapshot: snapshot,
        labelsVerify: verify,
      );
      addTearDown(cubit.close);
      await cubit.start();
      await cubit.saveLabels();
      await cubit.verifyLabels();
      expect(
        cubit.state.labelsFailure,
        isA<LegacyRescueLabelsWrongFileFailure>(),
      );

      // The no-PIN store resumes the same session and captures its labels
      // again: the same bytes were read, so the failed readback still explains
      // the screen and only the proof stays gone.
      await cubit.lock();
      await cubit.recaptureLabels();

      expect(cubit.state.labelsRevision, 1);
      expect(
        cubit.state.labelsFailure,
        isA<LegacyRescueLabelsWrongFileFailure>(),
      );
      expect(cubit.state.labelsSaved, isTrue);
      expect(cubit.state.labelsVerified, isFalse);
    });

    test(
      'a failed save on the earlier revision does not survive a new capture',
      () async {
        final snapshot = FakeLabelsSnapshotPort(count: 3, revision: 1);
        final save = FakeLabelsSavePort(
          save: Future.value(const Err(LegacyRescueLabelsWrongFileFailure())),
        );
        final cubit = buildLegacyRescueCubit(
          rescue: FakeRescuePort(pinRequired: true),
          labelsSnapshot: snapshot,
          labelsSave: save,
        );
        addTearDown(cubit.close);
        await cubit.start();
        await cubit.submitPin('1234');
        await cubit.saveLabels();

        expect(
          cubit.state.labelsFailure,
          isA<LegacyRescueLabelsWrongFileFailure>(),
        );
        expect(
          cubit.state.labelsSaved,
          isFalse,
          reason: 'a failed save clears its own proof',
        );

        // The reauthorization captures different validated bytes. The reason
        // described a file action on the previous ones, and no proof existed
        // for them either, so it cannot stay on screen as if it applied here.
        snapshot.onCapture = Future.value(
          const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 2)),
        );
        await cubit.lock();
        await cubit.submitPin('1234');

        expect(cubit.state.labelsRevision, 2);
        expect(cubit.state.labelsFailure, isNull);
        expect(cubit.state.labelsSaved, isFalse);
        expect(cubit.state.labelsVerified, isFalse);
      },
    );

    test(
      'a proven save on the earlier revision still reads as outdated',
      () async {
        final snapshot = FakeLabelsSnapshotPort(count: 3, revision: 1);
        final cubit = buildLegacyRescueCubit(
          rescue: FakeRescuePort(pinRequired: true),
          labelsSnapshot: snapshot,
        );
        addTearDown(cubit.close);
        await cubit.start();
        await cubit.submitPin('1234');
        await cubit.saveLabels();
        expect(cubit.state.labelsSaved, isTrue);

        snapshot.onCapture = Future.value(
          const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 2)),
        );
        await cubit.lock();
        await cubit.submitPin('1234');

        expect(cubit.state.labelsRevision, 2);
        expect(cubit.state.labelsSaved, isFalse);
        expect(
          cubit.state.labelsFailure,
          isA<LegacyRescueLabelsOutdatedFailure>(),
          reason: 'the saved file covers bytes that are no longer current',
        );
      },
    );

    test('a changed expected inventory fails closed', () async {
      var wallets = ['w1', 'w2'];
      final rescue = FakeRescuePort(
        onInspect: () async => Ok(legacyRescueReady(wallets: wallets)),
      );
      final cubit = await started(
        rescue: rescue,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
      );
      addTearDown(cubit.close);
      await openEveryWallet(cubit);
      cubit.setAttested(true);

      wallets = ['w1', 'w3'];
      await cubit.checkStorageAgain();

      expect(cubit.state.stage, LegacyRescueStage.terminal);
      expect(cubit.state.terminal, LegacyRescueTerminal.ambiguous);
      expect(cubit.state.attested, isFalse);
      expect(cubit.state.nextStepsUnlocked, isFalse);
    });

    test(
      'an unchanged inventory keeps the attestation across a recheck',
      () async {
        final cubit = await started(
          labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
        );
        addTearDown(cubit.close);
        await openEveryWallet(cubit);
        cubit.setAttested(true);

        await cubit.checkStorageAgain();

        expect(cubit.state.stage, LegacyRescueStage.backup);
        expect(cubit.state.storageRechecked, isTrue);
        expect(cubit.state.attested, isTrue);
        expect(cubit.state.allExpectedWalletsOpened, isTrue);
        expect(cubit.state.nextStepsUnlocked, isTrue);
      },
    );
  });

  group('final gate', () {
    test('a wallet that becomes unreadable closes the next steps again', () async {
      final rescue = FakeRescuePort();
      final cubit = await started(
        rescue: rescue,
        labelsSnapshot: FakeLabelsSnapshotPort(count: 0),
      );
      addTearDown(cubit.close);
      await openEveryWallet(cubit);
      cubit.setAttested(true);
      expect(cubit.state.nextStepsUnlocked, isTrue);

      // The store is still the same inventory, but one wallet can no longer be
      // read: the attestation covered a phrase that is now unavailable.
      rescue.onRead = (_) async =>
          const Err(LegacyRescueSecretUnreadableFailure());
      final _ = await cubit.readWalletSecret(const LegacyRescueWalletRef('w1'));

      expect(walletOf(cubit, 'w1').isUnreadable, isTrue);
      expect(cubit.state.attestationAvailable, isFalse);
      expect(
        cubit.state.nextStepsUnlocked,
        isFalse,
        reason: 'an unreadable wallet must close the final instructions',
      );
    });
  });

  group('admission and the lifecycle lock', () {
    test('a lock during the first inspection stops it before it prepares the '
        'store', () async {
      final transport = FakeLegacyRescueTransport();
      final gate = Completer<void>();
      transport.pendingInspection = gate;
      final cubit = cubitOver(adapterOver(transport));
      addTearDown(cubit.close);

      final starting = cubit.start();
      await pumpEventQueue();
      expect(transport.calls, ['inspect']);

      // The app goes inactive while the native classification is suspended.
      await cubit.lock();
      gate.complete();
      await starting;

      expect(
        transport.calls,
        ['inspect'],
        reason:
            'the preparation that reads the historical PIN state and starts '
            'its persistent budget never runs in the background',
      );
      expect(
        cubit.state.stage,
        LegacyRescueStage.admitting,
        reason: 'nothing is admitted while the app is away',
      );
      expect(transport.pins, isEmpty);

      // Only the foreground may admit again, and it does so exactly once.
      await cubit.resume();

      expect(transport.calls, [
        'inspect',
        'inspect',
        'prepare',
      ], reason: 'one fresh classification, then its preparation');
      expect(cubit.state.stage, LegacyRescueStage.pinGate);
      expect(cubit.state.pinRequired, isTrue);

      // A resume with no new lock never admits a second time.
      await cubit.resume();
      expect(transport.calls.where((call) => call == 'inspect'), hasLength(2));
      expect(transport.calls.where((call) => call == 'prepare'), hasLength(1));
    });

    test(
      'a resume overtaken by a second lock never admits while away',
      () async {
        final transport = FakeLegacyRescueTransport();
        final gate = Completer<void>();
        transport.pendingInspection = gate;
        final cubit = cubitOver(adapterOver(transport));
        addTearDown(cubit.close);

        final starting = cubit.start();
        await pumpEventQueue();
        expect(transport.calls, ['inspect']);

        // inactive → resumed → inactive, with this same first classification
        // suspended throughout: the resume is requested while the attempt is in
        // flight, so the second lock must discard it instead of leaving it for
        // the attempt's answer to consume.
        await cubit.lock();
        await cubit.resume();
        await cubit.lock();
        await pumpEventQueue();
        expect(
          transport.calls,
          ['inspect'],
          reason: 'a lock only revokes; no admission starts in the background',
        );

        // The first inspection answers while the app is still away.
        gate.complete();
        await starting;
        await pumpEventQueue();

        expect(
          transport.calls.where((call) => call == 'inspect'),
          hasLength(1),
          reason: 'the stale resume never starts a second classification',
        );
        expect(
          transport.calls.where((call) => call == 'prepare'),
          isEmpty,
          reason: 'the store is not prepared while the app is away',
        );
        expect(cubit.state.stage, LegacyRescueStage.admitting);

        // The next foreground resume admits exactly once.
        await cubit.resume();
        expect(
          transport.calls.where((call) => call == 'inspect'),
          hasLength(2),
        );
        expect(
          transport.calls.where((call) => call == 'prepare'),
          hasLength(1),
        );
        expect(cubit.state.stage, LegacyRescueStage.pinGate);
      },
    );

    test('a lock during the resumed admission cancels that one too', () async {
      final transport = FakeLegacyRescueTransport();
      final first = Completer<void>();
      transport.pendingInspection = first;
      final cubit = cubitOver(adapterOver(transport));
      addTearDown(cubit.close);

      final starting = cubit.start();
      await pumpEventQueue();
      await cubit.lock();
      first.complete();
      await starting;
      expect(cubit.state.stage, LegacyRescueStage.admitting);

      // The resume starts a second classification, which a second lock ends
      // while it is suspended too.
      final second = Completer<void>();
      transport.pendingInspection = second;
      final resuming = cubit.resume();
      await pumpEventQueue();
      expect(transport.calls.where((call) => call == 'inspect'), hasLength(2));

      await cubit.lock();
      second.complete();
      await resuming;

      expect(
        transport.calls.where((call) => call == 'prepare'),
        isEmpty,
        reason: 'neither attempt prepared the store while the app was away',
      );
      expect(cubit.state.stage, LegacyRescueStage.admitting);

      transport.pendingInspection = null;
      await cubit.resume();

      expect(transport.calls.where((call) => call == 'inspect'), hasLength(3));
      expect(transport.calls.where((call) => call == 'prepare'), hasLength(1));
      expect(cubit.state.stage, LegacyRescueStage.pinGate);
    });

    test('a session that survived its lock is never admitted again', () async {
      final transport = FakeLegacyRescueTransport();
      final cubit = cubitOver(adapterOver(transport));
      addTearDown(cubit.close);

      await cubit.start();
      expect(cubit.state.stage, LegacyRescueStage.pinGate);

      await cubit.lock();
      expect(cubit.state.stage, LegacyRescueStage.pinGate);
      expect(
        transport.calls.where((call) => call == 'lock'),
        hasLength(1),
        reason: 'the prepared session is closed natively, as before',
      );

      await cubit.resume();

      expect(
        transport.calls.where((call) => call == 'inspect'),
        hasLength(1),
        reason: 'an admitted session keeps its admission',
      );
      expect(transport.calls.where((call) => call == 'prepare'), hasLength(1));
      expect(cubit.state.stage, LegacyRescueStage.pinGate);
    });
  });
}
