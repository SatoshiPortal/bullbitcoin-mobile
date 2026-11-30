import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/testing.dart';

import 'fakes.dart';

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
      expect((failure! as LegacyRescuePinLockedFailure).remainingSeconds, 42);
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

        expect(cubit.state.walletById('w1')!.isUnreadable, isTrue);
        expect(cubit.state.walletById('w2')!.isOpened, isTrue);
        expect(cubit.state.attestationAvailable, isFalse);
        expect(cubit.state.anyWalletUnreadable, isTrue);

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
        expect(cubit.state.walletById('w1')!.isUnreadable, isTrue);

        readable = true;
        final _ = await cubit.readWalletSecret(
          const LegacyRescueWalletRef('w1'),
        );

        final wallet = cubit.state.walletById('w1')!;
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
      final first = cubit.state.walletById('w1')!.wallet;
      final opened = await cubit.readWalletSecret(first);
      expect(opened, isA<Ok<LegacyRescueSecret, LegacyRescueFailure>>());
      cubit.markWalletOpened('w1');
      expect(cubit.state.walletById('w1')!.isOpened, isTrue);

      final second = cubit.state.walletById('w2')!.wallet;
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
        final reopened = cubit.state.walletById('w2')!.wallet;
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

      final first = cubit.state.walletById('w1')!.wallet;
      final result = await cubit.readWalletSecret(first);

      expect(result, isA<Err<LegacyRescueSecret, LegacyRescueFailure>>());
      expect(cubit.state.stage, LegacyRescueStage.backup);
      expect(cubit.state.walletById('w1')!.isUnreadable, isTrue);
      expect(cubit.state.walletById('w2')!.isUnreadable, isFalse);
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
        expect(cubit.state.walletById('w1')!.isUnreadable, isTrue);
        expect(cubit.state.walletById('w2')!.isUnreadable, isFalse);
        expect(rescue.readCalls, 0, reason: 'an unreadable entry is not read');

        // Only the readable wallet can be opened; the unreadable one keeps its
        // card and its support action.
        final readable = cubit.state.walletById('w2')!;
        final _ = await cubit.readWalletSecret(readable.wallet);
        cubit.markWalletOpened('w2');
        expect(cubit.state.walletById('w2')!.isOpened, isTrue);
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

        expect(cubit.state.walletById('w1')!.isUnreadable, isTrue);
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

        final wallet = cubit.state.walletById('w1')!;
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

      expect(cubit.state.walletById('w1')!.isUnreadable, isTrue);
      expect(cubit.state.attestationAvailable, isFalse);
      expect(
        cubit.state.nextStepsUnlocked,
        isFalse,
        reason: 'an unreadable wallet must close the final instructions',
      );
    });
  });
}
