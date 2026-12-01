import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/testing.dart';
import 'package:startup/testing.dart';

import 'fakes.dart';

/// The `no_screenshot` plugin flips the OS capture flag through this channel.
const _privacyChannel = MethodChannel('com.flutterplaza.no_screenshot_methods');

Widget _screen({
  LegacyRescuePort? rescue,
  FakeLabelsSnapshotPort? snapshot,
  LegacyLabelsSavePort? save,
  LegacyLabelsVerifyPort? verify,
  LegacyRescueSecretViewer? viewer,
}) {
  return LegacyRescueScreen(
    rescue: rescue ?? FakeRescuePort(),
    labelsSnapshot: snapshot ?? FakeLabelsSnapshotPort(count: 0),
    labelsSave: save ?? FakeLabelsSavePort(),
    labelsVerify: verify ?? FakeLabelsVerifyPort(),
    secretViewer: viewer ?? (_, _, _) => const Text('SEED WORDS'),
    onContactSupport: (_, {String? message}) {},
  );
}

Future<void> _settle(WidgetTester tester) async {
  // The screen starts, acquires capture protection and reads through the
  // ports asynchronously; a loader animates meanwhile, so pump a bounded
  // number of frames instead of settling.
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _pump(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(screen);
  await _settle(tester);
}

Future<void> _tap(
  WidgetTester tester,
  Finder finder, {
  bool warnIfMissed = true,
}) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder, warnIfMissed: warnIfMissed);
  await _settle(tester);
}

/// Opens the first wallet that is still closed and returns once its sealed
/// viewer rendered.
Future<void> _openWallet(WidgetTester tester) async {
  await _tap(tester, find.text('Show recovery phrase and passphrase').first);
  expect(find.text('SEED WORDS'), findsWidgets);
}

Future<void> _openEveryWallet(WidgetTester tester, int count) async {
  for (var index = 0; index < count; index++) {
    await _openWallet(tester);
  }
}

Future<void> _attest(WidgetTester tester) async {
  await _tap(tester, find.byType(BullCheckbox));
  expect(
    tester.widget<BullCheckbox>(find.byType(BullCheckbox)).checked,
    isTrue,
  );
}

/// Records every platform call the capture-protection controller makes, in
/// order, so a test can prove the flag was handed back before a file action.
List<String> _recordPrivacyCalls() {
  final calls = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_privacyChannel, (call) async {
        calls.add(call.method);
        return true;
      });
  return calls;
}

/// A save port that records which privacy call had settled when the action
/// started: the file picker must not open while capture is still blocked.
final class _RecordingLabelsSavePort implements LegacyLabelsSavePort {
  _RecordingLabelsSavePort(this.privacyCalls);

  final List<String> privacyCalls;
  int calls = 0;
  String? privacyCallAtStart;

  @override
  Future<Result<void, LegacyRescueFailure>> save() {
    calls++;
    privacyCallAtStart = privacyCalls.isEmpty ? null : privacyCalls.last;
    return Future.value(const Ok(null));
  }
}

/// The verify counterpart of [_RecordingLabelsSavePort].
final class _RecordingLabelsVerifyPort implements LegacyLabelsVerifyPort {
  _RecordingLabelsVerifyPort(this.privacyCalls);

  final List<String> privacyCalls;
  int calls = 0;
  String? privacyCallAtStart;

  @override
  Future<Result<void, LegacyRescueFailure>> verify() {
    calls++;
    privacyCallAtStart = privacyCalls.isEmpty ? null : privacyCalls.last;
    return Future.value(const Ok(null));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Object answer = true;

  setUp(() async {
    answer = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_privacyChannel, (call) async {
          if (call.method != 'screenshotOff') return true;
          if (answer case final Exception exception) throw exception;
          return answer;
        });
    // The protection controller is a process-wide singleton: drain it to a
    // known baseline before each screen mounts.
    for (var i = 0; i < 100; i++) {
      await ScreenCaptureProtection.instance.release();
    }
    ScreenCaptureProtection.instance.enabledByUser = true;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_privacyChannel, null);
  });

  testWidgets(
    'an unreadable store warns, offers support and never a migration',
    (tester) async {
      await _pump(
        tester,
        _screen(
          rescue: FakeRescuePort(
            onInspect: () async =>
                const Err(LegacyRescueStoreUnreadableFailure()),
          ),
        ),
      );

      expect(find.text('We can’t read your old wallets'), findsOneWidget);
      expect(find.text('Do not uninstall this app'), findsOneWidget);
      expect(
        find.text(
          'Contact support. Do not uninstall the app, erase its data or reset your phone.',
        ),
        findsOneWidget,
      );
      expect(find.text('Contact support'), findsOneWidget);
      expect(find.text('Check storage again'), findsOneWidget);
      expect(find.byType(BullCheckbox), findsNothing);
      expect(find.text('Next steps'), findsNothing);
      expect(find.text('Save labels file'), findsNothing);
      expect(find.text('Back up your wallets'), findsNothing);

      await _tap(tester, find.text('Check storage again'));
      expect(
        find.text('Storage checked again. It is still not readable.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('an ambiguous store warns identically and stays terminal', (
    tester,
  ) async {
    await _pump(
      tester,
      _screen(
        rescue: FakeRescuePort(
          onInspect: () async => Ok(
            const LegacyRescueBlocked(LegacyRescueBlockedCause.storeAmbiguous),
          ),
        ),
      ),
    );

    expect(find.text('Your old wallets need a closer look'), findsOneWidget);
    expect(find.text('Do not uninstall this app'), findsOneWidget);
    expect(find.byType(BullCheckbox), findsNothing);
    expect(find.text('Check storage again'), findsOneWidget);
    expect(find.text('Next steps'), findsNothing);
  });

  testWidgets('the PIN gate clears the entered digits after a refusal', (
    tester,
  ) async {
    final rescue = FakeRescuePort(
      pinRequired: true,
      onAuthorize: (_) async => const Err(LegacyRescuePinRejectedFailure()),
    );
    await _pump(tester, _screen(rescue: rescue));

    expect(find.text('Enter your PIN'), findsOneWidget);

    for (final digit in ['1', '2', '3', '4']) {
      await _tap(tester, find.text(digit));
    }
    await _tap(tester, find.text('Unlock'));

    expect(find.text('That PIN is not correct. Try again.'), findsOneWidget);
    expect(rescue.authorizeCalls, 1);
    expect(rescue.lastPin, '1234');

    // The digits are gone, so the primary action cannot fire again by itself.
    await _tap(tester, find.text('Unlock'), warnIfMissed: false);
    expect(rescue.authorizeCalls, 1);
  });

  testWidgets('a locked PIN budget shows the native cooldown', (tester) async {
    final rescue = FakeRescuePort(
      pinRequired: true,
      onAuthorize: (_) async => const Err(LegacyRescuePinLockedFailure(30)),
    );
    await _pump(tester, _screen(rescue: rescue));

    for (final digit in ['1', '2', '3', '4']) {
      await _tap(tester, find.text(digit));
    }
    await _tap(tester, find.text('Unlock'));

    expect(
      find.text('Too many attempts. Try again in 30 seconds.'),
      findsOneWidget,
    );
    expect(find.text('Enter your PIN'), findsOneWidget);
  });

  testWidgets('opening one of two wallets keeps the confirmation disabled', (
    tester,
  ) async {
    await _pump(tester, _screen());

    expect(find.text('Back up your wallets'), findsOneWidget);
    await _openWallet(tester);

    final checkbox = tester.widget<BullCheckbox>(find.byType(BullCheckbox));
    expect(checkbox.disabled, isTrue);
    expect(checkbox.onChanged, isNull);
    expect(
      find.text(
        'Open the recovery phrase and passphrase for every wallet before you confirm.',
      ),
      findsOneWidget,
    );
    expect(find.text('Next steps'), findsNothing);
  });

  testWidgets(
    'two opened wallets and the attestation are not enough while labels are unresolved',
    (tester) async {
      await _pump(tester, _screen(snapshot: FakeLabelsSnapshotPort(count: 3)));

      await _openEveryWallet(tester, 2);
      await _attest(tester);

      expect(find.text('3 transaction labels found.'), findsOneWidget);
      expect(find.text('Next steps'), findsNothing);

      await _tap(tester, find.text('Save labels file'));
      expect(
        find.text(
          'Labels file saved. Keep it somewhere you can find after reinstalling.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Next steps'),
        findsNothing,
        reason: 'saving is not proof',
      );

      await _tap(tester, find.text('Verify saved labels'));
      expect(
        find.text('Labels verified. Every label was read back from the file.'),
        findsOneWidget,
      );
      expect(find.text('Next steps'), findsOneWidget);
      expect(
        find.text(
          'Open Settings > Backup > Labels and import the labels file you saved.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('a pending labels read is not reported as a failure', (
    tester,
  ) async {
    final pending =
        Completer<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>>();
    await _pump(
      tester,
      _screen(snapshot: FakeLabelsSnapshotPort(capture: pending.future)),
    );

    expect(
      find.text(
        'Your transaction labels could not be read. Try again, or contact support.',
      ),
      findsNothing,
    );

    pending.complete(
      const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 1)),
    );
    await _settle(tester);
    expect(find.text('3 transaction labels found.'), findsOneWidget);
  });

  testWidgets(
    'a wrong readback keeps the instructions hidden and the attestation',
    (tester) async {
      final verify = FakeLabelsVerifyPort(
        verify: Future.value(const Err(LegacyRescueLabelsWrongFileFailure())),
      );
      await _pump(
        tester,
        _screen(snapshot: FakeLabelsSnapshotPort(count: 3), verify: verify),
      );

      await _openEveryWallet(tester, 2);
      await _attest(tester);
      await _tap(tester, find.text('Save labels file'));
      await _tap(tester, find.text('Verify saved labels'));

      expect(
        find.text(
          'That file does not match the labels export. Select the same file you saved and try again.',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<BullCheckbox>(find.byType(BullCheckbox)).checked,
        isTrue,
      );
      expect(find.text('Next steps'), findsNothing);

      verify.onVerify = Future.value(const Ok(null));
      await _tap(tester, find.text('Verify saved labels'));
      expect(find.text('Next steps'), findsOneWidget);
    },
  );

  testWidgets('a cancelled save explains itself even without a saved proof', (
    tester,
  ) async {
    final save = FakeLabelsSavePort(
      save: Future.value(const Err(LegacyRescueLabelsSaveCancelledFailure())),
    );
    await _pump(
      tester,
      _screen(snapshot: FakeLabelsSnapshotPort(count: 3), save: save),
    );

    await _tap(tester, find.text('Save labels file'));

    expect(
      find.text(
        'No file was selected. The labels file was not saved. Try again.',
      ),
      findsOneWidget,
      reason: 'the reason is rendered outside the saved-proof branch',
    );
    expect(find.text('Verify saved labels'), findsNothing);
    expect(
      find.text(
        'Labels file saved. Keep it somewhere you can find after reinstalling.',
      ),
      findsNothing,
    );
    expect(find.text('Next steps'), findsNothing);
  });

  testWidgets(
    'a resumed capture hides the previous zero count and its guidance',
    (tester) async {
      final snapshot = FakeLabelsSnapshotPort(count: 0);
      await _pump(tester, _screen(snapshot: snapshot));
      expect(
        find.text(
          'No transaction labels were found. There is nothing to export.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('You do not need a labels file to continue.'),
        findsOneWidget,
      );

      final pending =
          Completer<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>>();
      snapshot.onCapture = pending.future;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _settle(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);

      expect(snapshot.calls, 2, reason: 'the resume recaptures the source');
      expect(
        find.text(
          'No transaction labels were found. There is nothing to export.',
        ),
        findsNothing,
        reason: 'the old zero count is not evidence while the capture runs',
      );
      expect(
        find.text('You do not need a labels file to continue.'),
        findsNothing,
        reason: 'the stale no-file guidance is not shown during the capture',
      );
      expect(find.text('0 transaction labels found.'), findsNothing);
      expect(find.text('Save labels file'), findsNothing);
      expect(find.byType(BullLoader), findsOneWidget);

      pending.complete(
        const Ok(LegacyLabelsSnapshotStatus(count: 3, revision: 1)),
      );
      await _settle(tester);
      expect(find.text('3 transaction labels found.'), findsOneWidget);
      expect(find.text('Save labels file'), findsOneWidget);
    },
  );

  testWidgets(
    'saving the labels file hands capture protection back before the picker',
    (tester) async {
      final privacyCalls = _recordPrivacyCalls();
      final save = _RecordingLabelsSavePort(privacyCalls);
      await _pump(
        tester,
        _screen(snapshot: FakeLabelsSnapshotPort(count: 3), save: save),
      );

      await _openWallet(tester);
      expect(find.text('SEED WORDS'), findsOneWidget);
      expect(privacyCalls.last, 'screenshotOff');

      await _tap(tester, find.text('Save labels file'));

      expect(save.calls, 1);
      expect(
        save.privacyCallAtStart,
        'screenshotOn',
        reason: 'the capture flag is cleared before the file action starts',
      );
      expect(
        find.text('SEED WORDS'),
        findsNothing,
        reason: 'no phrase stays painted while capture is not blocked',
      );

      // A later reveal takes the protection back before it paints again.
      await _tap(
        tester,
        find.text('Show recovery phrase and passphrase').first,
      );
      expect(find.text('SEED WORDS'), findsOneWidget);
      expect(privacyCalls.last, 'screenshotOff');
    },
  );

  testWidgets('verifying the saved labels hands capture protection back too', (
    tester,
  ) async {
    final privacyCalls = _recordPrivacyCalls();
    final verify = _RecordingLabelsVerifyPort(privacyCalls);
    await _pump(
      tester,
      _screen(snapshot: FakeLabelsSnapshotPort(count: 3), verify: verify),
    );

    await _openWallet(tester);
    await _tap(tester, find.text('Save labels file'));
    // Reveal again after the save handed the protection back, so this action
    // has a phrase on screen to close.
    await _tap(tester, find.text('Show recovery phrase and passphrase').first);
    expect(find.text('SEED WORDS'), findsOneWidget);

    await _tap(tester, find.text('Verify saved labels'));

    expect(verify.calls, 1);
    expect(
      verify.privacyCallAtStart,
      'screenshotOn',
      reason: 'the capture flag is cleared before the readback starts',
    );
    expect(find.text('SEED WORDS'), findsNothing);
  });

  testWidgets(
    'capture is handed back only after the frame that closes the phrase',
    (tester) async {
      var armed = false;
      final releaseProbes = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_privacyChannel, (call) async {
            if (!armed || call.method != 'screenshotOn') return true;
            // Probed at the exact moment the OS capture flag is cleared: the
            // phrase must already be out of the painted tree.
            releaseProbes.add(
              find.text('SEED WORDS').evaluate().isEmpty ? 'closed' : 'painted',
            );
            return true;
          });
      final save = FakeLabelsSavePort();
      await _pump(
        tester,
        _screen(snapshot: FakeLabelsSnapshotPort(count: 3), save: save),
      );

      await _openWallet(tester);
      expect(find.text('SEED WORDS'), findsOneWidget);

      armed = true;
      await _tap(tester, find.text('Save labels file'));

      expect(
        releaseProbes,
        ['closed'],
        reason:
            'the release follows the frame that painted the closed cards, never '
            'a frame that still shows the phrase',
      );
      expect(save.calls, 1);
      expect(find.text('SEED WORDS'), findsNothing);
      armed = false;
    },
  );

  testWidgets('hiding a phrase does not revoke its opening', (tester) async {
    await _pump(tester, _screen());

    await _openWallet(tester);
    await _tap(tester, find.text('Hide recovery phrase and passphrase').first);
    expect(find.text('SEED WORDS'), findsNothing);

    // The other wallet is the only closed one left.
    await _tap(tester, find.text('Show recovery phrase and passphrase').last);
    expect(find.text('SEED WORDS'), findsOneWidget);

    expect(
      tester.widget<BullCheckbox>(find.byType(BullCheckbox)).onChanged,
      isNotNull,
      reason: 'both wallets rendered their sealed viewer at least once',
    );
    await _attest(tester);
    expect(find.text('Next steps'), findsOneWidget);
  });

  testWidgets(
    'a denied capture protection never claims the phrase was loaded',
    (tester) async {
      answer = false;
      await _pump(tester, _screen());

      await _tap(
        tester,
        find.text('Show recovery phrase and passphrase').first,
      );

      expect(find.text('SEED WORDS'), findsNothing);
      expect(find.text('Loaded from the old store'), findsNothing);
      expect(
        find.text(
          'Screen protection is unavailable, so the recovery phrase stays hidden.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a reveal waiting on capture protection cannot read after a lock',
    (tester) async {
      // The OS capture flag does not answer yet: the reveal is waiting on it
      // when the session ends.
      final pending = Completer<bool>();
      var armed = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_privacyChannel, (call) async {
            if (call.method != 'screenshotOff') return true;
            if (!armed) return true;
            return pending.future;
          });
      final rescue = FakeRescuePort();
      await _pump(tester, _screen(rescue: rescue));
      expect(rescue.inspectCalls, 1);
      expect(rescue.readCalls, 0);

      await tester.ensureVisible(
        find.text('Show recovery phrase and passphrase').first,
      );
      await tester.pump();
      armed = true;
      await tester.tap(find.text('Show recovery phrase and passphrase').first);
      await tester.pump();
      expect(rescue.readCalls, 0, reason: 'the read waits on the protection');

      // The app is backgrounded while the old card is still mounted and its
      // protection has not answered. The lock ends the session and advances
      // its epoch, but the card is not rebuilt yet.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);

      // The protection answers before the next frame, so that old card resumes
      // its reveal with the session it started in.
      pending.complete(true);
      await tester.pump();
      await _settle(tester);

      expect(
        rescue.readCalls,
        0,
        reason: 'the reveal belongs to the session the lock ended',
      );
      expect(rescue.authorizeCalls, 0);
      expect(rescue.revokeCalls, greaterThanOrEqualTo(1));
      expect(find.text('SEED WORDS'), findsNothing);
      expect(find.text('Loaded from the old store'), findsNothing);
    },
  );

  testWidgets('a failed read never claims the phrase was loaded', (
    tester,
  ) async {
    final rescue = FakeRescuePort(
      onRead: (_) async => const Err(LegacyRescueUnexpectedFailure()),
    );
    await _pump(tester, _screen(rescue: rescue));

    await _tap(tester, find.text('Show recovery phrase and passphrase').first);

    expect(
      find.text('Something went wrong. Try again, or contact support.'),
      findsOneWidget,
    );
    expect(find.text('SEED WORDS'), findsNothing);
    expect(find.text('Loaded from the old store'), findsNothing);
  });

  testWidgets('the success row appears only once the sealed viewer mounted', (
    tester,
  ) async {
    await _pump(tester, _screen());

    // Before any reveal nothing claims a load.
    expect(find.text('Loaded from the old store'), findsNothing);

    await _openWallet(tester);
    expect(find.text('SEED WORDS'), findsOneWidget);
    expect(find.text('Loaded from the old store'), findsOneWidget);

    await _tap(tester, find.text('Hide recovery phrase and passphrase').first);
    expect(find.text('SEED WORDS'), findsNothing);
    expect(find.text('Loaded from the old store'), findsNothing);
  });

  testWidgets('hiding a pending reveal drops the stale handle', (tester) async {
    final firstRead =
        Completer<Result<LegacyRescueSecret, LegacyRescueFailure>>();
    var reads = 0;
    final rescue = FakeRescuePort(
      onRead: (wallet) {
        reads++;
        if (reads == 1) return firstRead.future;
        return Future.value(Ok(FakeLegacyRescueSecret(wallet.id)));
      },
    );
    await _pump(
      tester,
      _screen(
        rescue: rescue,
        viewer: (_, secret, _) =>
            Text('SEED ${(secret as FakeLegacyRescueSecret).walletId}'),
      ),
    );

    // The first reveal starts a slow native read, then the user hides it.
    await _tap(tester, find.text('Show recovery phrase and passphrase').first);
    await _tap(tester, find.text('Hide recovery phrase and passphrase').first);

    // A second reveal completes with the current handle.
    await _tap(tester, find.text('Show recovery phrase and passphrase').first);
    expect(find.text('SEED w1'), findsOneWidget);
    expect(find.text('Loaded from the old store'), findsOneWidget);

    // The abandoned read now settles: it must not replace what is on screen,
    // claim it was loaded, or record an opening of its own.
    firstRead.complete(Ok(const FakeLegacyRescueSecret('stale')));
    await _settle(tester);

    expect(find.text('SEED w1'), findsOneWidget);
    expect(find.text('SEED stale'), findsNothing);

    await _tap(tester, find.text('Hide recovery phrase and passphrase').first);
    expect(find.text('SEED w1'), findsNothing);
    expect(find.text('Loaded from the old store'), findsNothing);

    // The second wallet was never opened, so the confirmation stays disabled.
    expect(
      tester.widget<BullCheckbox>(find.byType(BullCheckbox)).onChanged,
      isNull,
    );
  });

  testWidgets('a revoked capture permission hides an already painted phrase', (
    tester,
  ) async {
    await _pump(tester, _screen());
    await _openWallet(tester);
    expect(find.text('SEED WORDS'), findsOneWidget);

    // A later platform pass refuses the repair, which takes the permission
    // back while the phrase is on screen.
    answer = false;
    final controller = ScreenCaptureProtection.instance;
    controller.enabledByUser = false;
    controller.enabledByUser = true;
    await _settle(tester);

    expect(find.text('SEED WORDS'), findsNothing);
    expect(
      find.text(
        'Screen protection is unavailable, so the recovery phrase stays hidden.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('zero labels unlock the instructions once attested', (
    tester,
  ) async {
    await _pump(tester, _screen());

    await _openEveryWallet(tester, 2);
    await _attest(tester);

    expect(find.text('Next steps'), findsOneWidget);
    expect(find.text('There are no labels to import.'), findsOneWidget);

    // The confirmation is reversible: unchecking closes the instructions.
    await _tap(tester, find.byType(BullCheckbox));
    expect(
      tester.widget<BullCheckbox>(find.byType(BullCheckbox)).checked,
      isFalse,
    );
    expect(find.text('Next steps'), findsNothing);
  });

  testWidgets('a wallet that cannot be read blocks only the confirmation', (
    tester,
  ) async {
    final rescue = FakeRescuePort(
      onRead: (wallet) async => wallet.id == 'w1'
          ? const Err(LegacyRescueSecretUnreadableFailure())
          : Ok(FakeLegacyRescueSecret(wallet.id)),
    );
    await _pump(tester, _screen(rescue: rescue));

    // w1 fails, w2 still opens: the failure is bounded to one card.
    await _tap(tester, find.text('Show recovery phrase and passphrase').first);
    expect(find.text('This wallet could not be read'), findsOneWidget);
    expect(find.text('Check this wallet again'), findsOneWidget);

    await _openWallet(tester);
    final checkbox = tester.widget<BullCheckbox>(find.byType(BullCheckbox));
    expect(checkbox.disabled, isTrue);
    expect(
      find.text(
        'One wallet could not be read. Confirmation stays unavailable until the storage can be read.',
      ),
      findsOneWidget,
    );
    expect(find.text('Next steps'), findsNothing);
  });

  testWidgets(
    'a raw-bytes wallet stays viewable but never offers the uninstall steps',
    (tester) async {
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
      await _pump(
        tester,
        _screen(rescue: rescue, snapshot: FakeLabelsSnapshotPort(count: 3)),
      );

      await _openEveryWallet(tester, 2);

      // Viewing, the other wallet and the labels section stay available.
      expect(find.text('SEED WORDS'), findsNWidgets(2));
      expect(find.text('Save labels file'), findsOneWidget);
      expect(
        find.text('This wallet needs another recovery path'),
        findsOneWidget,
      );
      expect(
        find.text(
          'This wallet was stored as raw seed bytes. This app can show the stored value but cannot turn it back into a recovery phrase. Do not uninstall or delete anything; contact support.',
        ),
        findsOneWidget,
      );

      // The confirmation and the final instructions stay closed.
      final checkbox = tester.widget<BullCheckbox>(find.byType(BullCheckbox));
      expect(checkbox.disabled, isTrue);
      expect(checkbox.onChanged, isNull);
      expect(
        find.text(
          'One wallet was stored as raw seed bytes. This app has no verified way to restore it from that backup, so the final steps stay locked. Do not uninstall or delete anything. Contact support.',
        ),
        findsOneWidget,
      );
      expect(find.text('Next steps'), findsNothing);
      expect(
        find.text(
          'Uninstall this app, then install the latest version of Bull Bitcoin.',
        ),
        findsNothing,
        reason: 'raw seed bytes must never lead to an uninstall instruction',
      );
    },
  );

  testWidgets('backgrounding veils the screen and locks the session', (
    tester,
  ) async {
    final rescue = FakeRescuePort(pinRequired: true);
    await _pump(tester, _screen(rescue: rescue));

    for (final digit in ['1', '2', '3', '4']) {
      await _tap(tester, find.text(digit));
    }
    await _tap(tester, find.text('Unlock'));
    await _openEveryWallet(tester, 2);
    await _attest(tester);
    expect(find.text('Next steps'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle(tester);

    expect(find.byKey(const Key('legacyRescueVeil')), findsOneWidget);
    expect(find.text('Enter your PIN'), findsOneWidget);
    expect(find.text('Next steps'), findsNothing);
    expect(find.text('SEED WORDS'), findsNothing);
    expect(rescue.revokeCalls, greaterThanOrEqualTo(1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);

    expect(find.byKey(const Key('legacyRescueVeil')), findsNothing);
    expect(find.text('Enter your PIN'), findsOneWidget);
  });

  testWidgets(
    'a refused capture protection keeps the phrase hidden until retried',
    (tester) async {
      answer = false;
      await _pump(tester, _screen());

      await _tap(
        tester,
        find.text('Show recovery phrase and passphrase').first,
      );

      expect(find.text('SEED WORDS'), findsNothing);
      expect(
        find.text(
          'Screen protection is unavailable, so the recovery phrase stays hidden.',
        ),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);

      answer = true;
      await _tap(tester, find.text('Try again'));
      expect(find.text('SEED WORDS'), findsOneWidget);
    },
  );

  testWidgets('wallet identifiers are neither painted nor announced', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      _screen(
        rescue: FakeRescuePort(
          onInspect: () async =>
              Ok(legacyRescueReady(wallets: const ['fp-a1b2c3', 'fp-d4e5f6'])),
        ),
      ),
    );

    expect(find.textContaining('fp-'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('fp-')), findsNothing);
    expect(find.text('Wallet 1'), findsOneWidget);
    expect(find.text('Wallet 2'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the host leaves the viewer\'s semantics untouched', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();

    await _pump(tester, _screen());
    await _openWallet(tester);

    // The host used to wrap the whole viewer in an exclusion, which also hid
    // the passphrase's copy action — the only way to obtain it. Sealing is now
    // the viewer's own job: the production viewer keeps its words and label
    // out and exposes only that control (see the copy action test), while the
    // screen passes whatever the viewer built straight through.
    expect(find.text('SEED WORDS'), findsOneWidget);
    expect(find.bySemanticsLabel('SEED WORDS'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the backup view meets the tap-target and labeling guidelines', (
    tester,
  ) async {
    await _pump(tester, _screen());
    await _openEveryWallet(tester, 2);

    expect(tester, meetsGuideline(androidTapTargetGuideline));
    expect(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets('resuming without a PIN captures the labels again', (
    tester,
  ) async {
    final snapshot = FakeLabelsSnapshotPort(count: 0, revision: 1);
    await _pump(tester, _screen(snapshot: snapshot));
    await _openEveryWallet(tester, 2);
    await _attest(tester);
    expect(find.text('Next steps'), findsOneWidget);
    expect(snapshot.calls, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle(tester);
    expect(
      snapshot.calls,
      1,
      reason: 'the snapshot is recaptured on resume, not while hidden',
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);

    expect(
      snapshot.calls,
      2,
      reason: 'the resumed session captures the labels source again',
    );
    expect(find.text('Next steps'), findsNothing);
    expect(find.text('Enter your PIN'), findsNothing);
  });

  testWidgets(
    'a lock during the first inspection admits it again only on resume',
    (tester) async {
      // The real adapter over the scripted transport: only a real revoke
      // cancels the classification that is already suspended natively.
      final transport = FakeLegacyRescueTransport();
      final gate = Completer<void>();
      transport.pendingInspection = gate;

      await tester.pumpWidget(
        _screen(
          rescue: LegacyRescueAdapter(
            open: ({cancellation}) =>
                openLegacyRescueForTest(transport, cancellation: cancellation),
          ),
        ),
      );
      await tester.pump();
      expect(transport.calls, ['inspect']);
      expect(find.text('Enter your PIN'), findsNothing);

      // The app becomes inactive while the classification is suspended. The
      // paused state disables frames, so only the ports are observed until the
      // resume rebuilds the screen.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      gate.complete();
      await tester.pump();

      expect(
        transport.calls,
        ['inspect'],
        reason:
            'the store is not prepared and the historical PIN budget is not '
            'started while the app is away',
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);

      expect(
        transport.calls,
        ['inspect', 'inspect', 'prepare'],
        reason: 'the resume is the only thing that admits again, exactly once',
      );
      expect(find.text('Enter your PIN'), findsOneWidget);

      // A later background pass keeps the admitted store: the resume recaptures
      // labels, it never admits a second time.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _settle(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);

      expect(transport.calls.where((call) => call == 'prepare'), hasLength(1));
      expect(transport.calls.where((call) => call == 'inspect'), hasLength(2));
      expect(find.text('Enter your PIN'), findsOneWidget);
    },
  );

  testWidgets('a lock during the first preparation revokes it on the engine', (
    tester,
  ) async {
    // The real adapter over the scripted transport: the opening holds the
    // engine before any rescue exists, so the screen's own lock has to reach
    // it there.
    final transport = FakeLegacyRescueTransport();
    final gate = Completer<void>();
    transport.pendingPreparation = gate;

    await tester.pumpWidget(
      _screen(
        rescue: LegacyRescueAdapter(
          open: ({cancellation}) =>
              openLegacyRescueForTest(transport, cancellation: cancellation),
        ),
      ),
    );
    await tester.pump();
    expect(transport.calls, ['inspect', 'prepare']);
    expect(find.text('Enter your PIN'), findsNothing);

    // The app becomes inactive while the native read of the historical PIN
    // state is still running.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();

    expect(
      transport.calls,
      ['inspect', 'prepare', 'lock'],
      reason:
          'the preparation already submitted is revoked on its own engine, '
          'so no queued or running read keeps the PIN budget in background',
    );

    gate.complete();
    await tester.pump();
    expect(
      find.text('Enter your PIN'),
      findsNothing,
      reason: 'the stale preparation never admits the screen',
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);

    expect(transport.calls, [
      'inspect',
      'prepare',
      'lock',
      'inspect',
      'prepare',
    ], reason: 'the resume admits the store exactly once after the lock');
    expect(find.text('Enter your PIN'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);

    expect(transport.calls.where((call) => call == 'prepare'), hasLength(2));
    expect(
      transport.calls.where((call) => call == 'lock'),
      hasLength(2),
      reason:
          'one lock for the cancelled preparation, one for the admitted '
          'session the later background pass ends',
    );
  });

  testWidgets(
    'a screen mounted while the app is away waits for the foreground',
    (tester) async {
      // The bootstrap awaits directories and logging before mounting the
      // rescue: the app can already have lost the foreground by then, so this
      // observer never receives that notification.
      final transport = FakeLegacyRescueTransport();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);

      await tester.pumpWidget(
        _screen(
          rescue: LegacyRescueAdapter(
            open: ({cancellation}) =>
                openLegacyRescueForTest(transport, cancellation: cancellation),
          ),
        ),
      );
      await _settle(tester);

      expect(
        transport.calls,
        isEmpty,
        reason: 'no inspection or preparation starts before the foreground',
      );
      expect(
        find.byKey(const Key('legacyRescueVeil')),
        findsOneWidget,
        reason: 'a mount that missed the notification is covered anyway',
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);

      expect(transport.calls, [
        'inspect',
        'prepare',
      ], reason: 'the foreground admits exactly once, immediately');
      expect(
        find.byKey(const Key('legacyRescueVeil')),
        findsNothing,
        reason: 'the resumed mount unveils itself',
      );
      expect(find.text('Enter your PIN'), findsOneWidget);

      // A later background pass keeps the admitted store: no second admission.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _settle(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(tester);

      expect(transport.calls.where((call) => call == 'inspect'), hasLength(1));
      expect(transport.calls.where((call) => call == 'prepare'), hasLength(1));
      expect(find.text('Enter your PIN'), findsOneWidget);
    },
  );

  testWidgets('a revealed PIN entry is reset and hidden after backgrounding', (
    tester,
  ) async {
    await _pump(tester, _screen(rescue: FakeRescuePort(pinRequired: true)));

    for (final digit in ['1', '2', '3']) {
      await _tap(tester, find.text(digit));
    }
    await _tap(tester, find.byTooltip('Show PIN'));
    var dots = tester.widget<BullPinDots>(find.byType(BullPinDots));
    expect(dots.obscure, isFalse);
    expect(dots.value, '123');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);

    dots = tester.widget<BullPinDots>(find.byType(BullPinDots));
    expect(dots.value, isEmpty, reason: 'the entered digits do not survive');
    expect(dots.obscure, isTrue, reason: 'the digits are not revealed again');
    expect(find.byTooltip('Show PIN'), findsOneWidget);
  });

  testWidgets('revealing the PIN takes capture protection first', (
    tester,
  ) async {
    answer = false;
    await _pump(tester, _screen(rescue: FakeRescuePort(pinRequired: true)));

    for (final digit in ['1', '2', '3', '4']) {
      await _tap(tester, find.text(digit));
    }
    await _tap(tester, find.byTooltip('Show PIN'));

    expect(
      find.byType(BullPinDots),
      findsNothing,
      reason: 'an unprotected frame never shows the digits',
    );
    expect(find.text('1234'), findsNothing);
    expect(
      find.text('Screen protection is unavailable, so the PIN stays hidden.'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);

    answer = true;
    await _tap(tester, find.text('Try again'));
    final dots = tester.widget<BullPinDots>(find.byType(BullPinDots));
    expect(dots.obscure, isFalse);
    expect(dots.value, '1234');
    expect(find.byTooltip('Hide PIN'), findsOneWidget);

    // A later pass takes the protection back: the digits are hidden again.
    answer = false;
    final controller = ScreenCaptureProtection.instance;
    controller.enabledByUser = false;
    controller.enabledByUser = true;
    await _settle(tester);

    expect(find.byType(BullPinDots), findsNothing);
    expect(find.text('1234'), findsNothing);
  });

  testWidgets('back never leaves the rescue', (tester) async {
    await _pump(tester, _screen());

    final popScope = tester.widget<PopScope<Object?>>(
      find.byKey(const Key('legacyRescuePopScope')),
    );
    expect(popScope.canPop, isFalse);

    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.text('Back up your wallets'), findsOneWidget);
  });
}
