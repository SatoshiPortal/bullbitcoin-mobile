import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullSpacing, BullSupportButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_backup.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/legacy_rescue_feature.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';
import 'package:legacy_rescue/src/legacy_rescue_view.dart';

import 'support/fakes.dart';

// BullTopBar renders titles in uppercase.
Finder _barTitle(String title) => find.text(title.toUpperCase());

/// The `no_screenshot` plugin flips the OS capture flag through this channel.
const _privacyChannel = MethodChannel('com.flutterplaza.no_screenshot_methods');

/// Grants capture protection, which is what a device reports when it accepted
/// the flag.
void _grantCaptureProtection() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_privacyChannel, (call) async => true);
}

/// Refuses capture protection, which is what a device reports when the flag
/// could not be set.
void _refuseCaptureProtection() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_privacyChannel, (call) async => false);
}

Widget _screen({
  LegacyRescueRepository? rescue,
  LegacyRescuePhraseViewer? viewer,
}) {
  return LegacyRescueView(
    rescue: rescue ?? FakeLegacyRescueRepository(),
    phraseViewer:
        viewer ??
        ((context, phrase) =>
            const ExcludeSemantics(child: Text('SEED WORDS'))),
    onContactSupport: (_, {String? message}) {},
  );
}

Future<void> _settle(WidgetTester tester) async {
  // The screen starts, acquires capture protection and reads through the port
  // asynchronously; a loader animates meanwhile, so pump a bounded number of
  // frames instead of settling.
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _pump(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(screen);
  await _settle(tester);
}

/// Mounts [screen] with the app already in the background.
///
/// A paused app schedules no frame, so the frame that builds the first tree is
/// requested in the foreground and the app pauses before it is drawn. That is
/// the bootstrap race the screen guards: the notification that would have
/// veiled a mounted screen precedes the one that mounts it.
Future<void> _pumpInBackground(WidgetTester tester, Widget screen) async {
  tester.binding.scheduleFrame();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  await _pump(tester, screen);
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

Future<void> _typePin(WidgetTester tester) async {
  for (final digit in ['1', '2', '3', '4']) {
    await _tap(tester, find.text(digit));
  }
}

/// Every string actually painted as text on screen.
Set<String> _visibleTexts(WidgetTester tester) => {
  for (final text in tester.widgetList<Text>(find.byType(Text))) ?text.data,
};

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_privacyChannel, null);
  });

  testWidgets('the readable store shows the approved backup screen', (
    tester,
  ) async {
    _grantCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 2)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[
        FakeLegacyRescuePhrase(),
        FakeLegacyRescuePhrase(),
      ]),
    );

    await _pump(tester, _screen(rescue: port));

    expect(find.text('Back up your recovery phrases'), findsOneWidget);
    expect(
      find.text(
        'These are the recovery phrases saved by the version you are '
        'upgrading from. Write them down exactly as shown.',
      ),
      findsOneWidget,
    );
    expect(find.text('Do not uninstall yet'), findsOneWidget);
    expect(
      find.text(
        'Write down every recovery phrase before you uninstall the app.',
      ),
      findsOneWidget,
    );
    expect(find.text('Wallet 1'), findsOneWidget);
    expect(find.text('Wallet 2'), findsOneWidget);
    expect(find.text('SHOW RECOVERY PHRASE'), findsNWidgets(2));
    expect(find.text('HIDE RECOVERY PHRASE'), findsNothing);
    // Nothing secret is painted while every card is closed.
    expect(find.text('SEED WORDS'), findsNothing);
    // The passphrase caveat is about an opened wallet, never the closed list.
    expect(find.textContaining('passphrase'), findsNothing);
  });

  testWidgets('opening one wallet paints only that wallet', (tester) async {
    _grantCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 2)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[
        FakeLegacyRescuePhrase(),
        FakeLegacyRescuePhrase(),
      ]),
    );
    await _pump(tester, _screen(rescue: port));

    await _tap(tester, find.text('SHOW RECOVERY PHRASE').first);

    expect(find.text('SEED WORDS'), findsOneWidget);
    expect(find.text('HIDE RECOVERY PHRASE'), findsOneWidget);
    expect(find.text('SHOW RECOVERY PHRASE'), findsOneWidget);
  });

  testWidgets('hiding a wallet closes only that wallet', (tester) async {
    _grantCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 2)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[
        FakeLegacyRescuePhrase(),
        FakeLegacyRescuePhrase(),
      ]),
    );
    await _pump(tester, _screen(rescue: port));
    await _tap(tester, find.text('SHOW RECOVERY PHRASE').first);
    await _tap(tester, find.text('SHOW RECOVERY PHRASE').first);
    expect(find.text('SEED WORDS'), findsNWidgets(2));

    await _tap(tester, find.text('HIDE RECOVERY PHRASE').first);

    expect(find.text('SEED WORDS'), findsOneWidget);
    expect(find.text('SHOW RECOVERY PHRASE'), findsOneWidget);
    expect(find.text('HIDE RECOVERY PHRASE'), findsOneWidget);
  });

  testWidgets(
    'a wallet that needs a passphrase shows the caveat only once opened',
    (tester) async {
      _grantCaptureProtection();
      final port = FakeLegacyRescueRepository(
        onOpen: () async => Ok(legacyRescueReady(seedCount: 2)),
        onReveal: (_) async => Ok(<LegacyRescuePhrase>[
          FakeLegacyRescuePhrase(),
          FakeLegacyRescuePhrase(hasPassphrase: true),
        ]),
      );
      await _pump(tester, _screen(rescue: port));

      expect(
        find.text(
          'A passphrase is also required to restore this wallet. The words '
          'alone are not enough.',
        ),
        findsNothing,
      );

      await _tap(tester, find.text('SHOW RECOVERY PHRASE').at(1));

      expect(
        find.text(
          'A passphrase is also required to restore this wallet. The words '
          'alone are not enough.',
        ),
        findsOneWidget,
      );
      // The sentence is the only mention: no value, no copy control.
      expect(find.textContaining('passphrase'), findsOneWidget);
      expect(find.text('Copy passphrase'), findsNothing);

      // The wallet without a passphrase never shows the caveat.
      await _tap(tester, find.text('SHOW RECOVERY PHRASE').first);
      expect(find.textContaining('passphrase'), findsOneWidget);
    },
  );

  testWidgets('a store with no PIN is revealed without a gate', (tester) async {
    _grantCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
    );

    await _pump(tester, _screen(rescue: port));

    expect(_barTitle('Enter your PIN'), findsNothing);
    expect(find.text('Wallet 1'), findsOneWidget);
    expect(port.pins, ['']);
  });

  testWidgets('the PIN gate submits the entered digits and clears them', (
    tester,
  ) async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async =>
          Ok(legacyRescueReady(pinRequired: true, seedCount: 1)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
    );
    await _pump(tester, _screen(rescue: port));

    expect(_barTitle('Enter your PIN'), findsOneWidget);
    await _typePin(tester);
    await _tap(tester, find.text('UNLOCK'));

    expect(port.pins, ['1234']);
    expect(find.text('Back up your recovery phrases'), findsOneWidget);
    expect(_barTitle('Enter your PIN'), findsNothing);
  });

  testWidgets('a refused PIN stays on the gate with its reason', (
    tester,
  ) async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      onReveal: (_) async => const Err(LegacyRescuePinRejectedFailure()),
    );
    await _pump(tester, _screen(rescue: port));

    await _typePin(tester);
    await _tap(tester, find.text('UNLOCK'));

    expect(_barTitle('Enter your PIN'), findsOneWidget);
    expect(find.text('That PIN is not correct. Try again.'), findsOneWidget);
    expect(find.text('SEED WORDS'), findsNothing);
  });

  testWidgets('a locked budget shows the remaining cooldown', (tester) async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      onReveal: (_) async => const Err(LegacyRescuePinLockedFailure(1500)),
    );
    await _pump(tester, _screen(rescue: port));

    await _typePin(tester);
    await _tap(tester, find.text('UNLOCK'));

    expect(
      find.text('Too many attempts. Try again in 1500 seconds.'),
      findsOneWidget,
    );
  });

  const unavailableTexts = {
    'Your wallets could not be read',
    'Try again. If this keeps happening, contact support. Do not uninstall '
        'the app, erase its data or reset your phone.',
    'TRY AGAIN',
    'Contact support',
  };

  testWidgets('a store that could not be read offers a retry, never the app', (
    tester,
  ) async {
    var readable = false;
    final port = FakeLegacyRescueRepository(
      onOpen: () async => readable
          ? Ok(legacyRescueReady(pinRequired: true))
          : const Err(LegacyRescueStoreUnreadableFailure()),
    );

    await _pump(tester, _screen(rescue: port));

    expect(_visibleTexts(tester), unavailableTexts);
    expect(find.text('SHOW RECOVERY PHRASE'), findsNothing);
    expect(find.text('Wallet 1'), findsNothing);

    readable = true;
    await _tap(tester, find.text('TRY AGAIN'));

    expect(port.openCalls, 2);
    expect(_barTitle('Enter your PIN'), findsOneWidget);
  });

  testWidgets('a reveal that failed offers a retry and shows no phrase', (
    tester,
  ) async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: false)),
      onReveal: (_) async => const Err(LegacyRescueStoreAmbiguousFailure()),
    );

    await _pump(tester, _screen(rescue: port));

    expect(_visibleTexts(tester), unavailableTexts);
    expect(find.text('SEED WORDS'), findsNothing);
  });

  testWidgets('evidence of wallets without any store is support only', (
    tester,
  ) async {
    final port = FakeLegacyRescueRepository(
      onOpen: () async => const Ok(LegacyRescueBlocked()),
    );

    await _pump(tester, _screen(rescue: port));

    expect(_visibleTexts(tester), {
      'Do not uninstall this app',
      'Contact support. Do not uninstall the app, erase its data or reset '
          'your phone.',
      'CONTACT SUPPORT',
    });
    expect(find.text('TRY AGAIN'), findsNothing);
  });

  testWidgets(
    'the reinstall step appears only once every phrase has been shown',
    (tester) async {
      _grantCaptureProtection();
      final port = FakeLegacyRescueRepository(
        onOpen: () async => Ok(legacyRescueReady(seedCount: 2)),
        onReveal: (_) async => Ok(<LegacyRescuePhrase>[
          FakeLegacyRescuePhrase(),
          FakeLegacyRescuePhrase(),
        ]),
      );
      await _pump(tester, _screen(rescue: port));
      final step = find.byKey(const Key('legacyRescueReinstallStep'));

      expect(find.text('Do not uninstall yet'), findsOneWidget);
      expect(step, findsNothing);

      await _tap(tester, find.text('SHOW RECOVERY PHRASE').first);
      expect(step, findsNothing);
      expect(find.text('Do not uninstall yet'), findsOneWidget);

      await _tap(tester, find.text('SHOW RECOVERY PHRASE').first);
      expect(step, findsOneWidget);
      expect(find.text('Reinstall the app to continue'), findsOneWidget);
      expect(find.text('Do not uninstall yet'), findsNothing);
    },
  );

  testWidgets('a phrase hidden behind refused protection was never shown', (
    tester,
  ) async {
    _refuseCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
    );
    await _pump(tester, _screen(rescue: port));

    await _tap(tester, find.text('SHOW RECOVERY PHRASE'));

    expect(find.byKey(const Key('legacyRescueReinstallStep')), findsNothing);
    expect(find.text('Do not uninstall yet'), findsOneWidget);
  });

  testWidgets(
    'a wallet that could not be read forbids the reinstall and asks for '
    'support',
    (tester) async {
      _grantCaptureProtection();
      final port = FakeLegacyRescueRepository(
        onOpen: () async => Ok(legacyRescueReady(seedCount: 2)),
        onReveal: (_) async =>
            Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
      )..unreadableWallets = 1;
      await _pump(tester, _screen(rescue: port));

      await _tap(tester, find.text('SHOW RECOVERY PHRASE'));

      expect(find.text('SEED WORDS'), findsOneWidget);
      expect(find.text('Wallet 2'), findsOneWidget);
      expect(
        find.text('The recovery phrase of this wallet could not be read.'),
        findsOneWidget,
      );
      expect(find.text('Do not uninstall this app'), findsOneWidget);
      expect(find.text('CONTACT SUPPORT'), findsOneWidget);
      expect(find.byKey(const Key('legacyRescueReinstallStep')), findsNothing);
      expect(find.text('Do not uninstall yet'), findsNothing);
    },
  );

  testWidgets('a store that may hold more wallets forbids the reinstall', (
    tester,
  ) async {
    _grantCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
    )..mayMissWallets = true;
    await _pump(tester, _screen(rescue: port));

    await _tap(tester, find.text('SHOW RECOVERY PHRASE'));

    expect(find.text('SEED WORDS'), findsOneWidget);
    expect(find.text('Do not uninstall this app'), findsOneWidget);
    expect(find.text('CONTACT SUPPORT'), findsOneWidget);
    expect(find.byKey(const Key('legacyRescueReinstallStep')), findsNothing);
  });

  testWidgets('wallets that could not be read are listed without any phrase', (
    tester,
  ) async {
    final port = FakeLegacyRescueRepository(
      onReveal: (_) async => const Ok(<LegacyRescuePhrase>[]),
    )..unreadableWallets = 2;
    await _pump(tester, _screen(rescue: port));

    expect(find.text('Wallet 1'), findsOneWidget);
    expect(find.text('Wallet 2'), findsOneWidget);
    expect(find.text('SHOW RECOVERY PHRASE'), findsNothing);
    expect(find.text('Do not uninstall this app'), findsOneWidget);
    expect(find.byKey(const Key('legacyRescueReinstallStep')), findsNothing);
  });

  testWidgets('the startup retry screen asks once and then waits', (
    tester,
  ) async {
    var retries = 0;
    await _pump(
      tester,
      LegacyRescueRetryView(
        onRetry: () => retries++,
        onContactSupport: (_, {String? message}) {},
      ),
    );

    expect(_visibleTexts(tester), unavailableTexts);
    final scope = tester.widget<PopScope>(
      find.byKey(const Key('legacyRescuePopScope')),
    );
    expect(scope.canPop, isFalse);

    await _tap(tester, find.text('TRY AGAIN'));

    expect(retries, 1);
    expect(find.text('TRY AGAIN'), findsNothing);
  });

  testWidgets('neither the retry nor the terminal state has a way back into '
      'the app', (tester) async {
    for (final admission
        in <Result<LegacyRescueAdmission, LegacyRescueFailure>>[
          const Err(LegacyRescueStoreUnreadableFailure()),
          const Ok(LegacyRescueBlocked()),
        ]) {
      final port = FakeLegacyRescueRepository(onOpen: () async => admission);
      await _pump(tester, _screen(rescue: port));

      final scope = tester.widget<PopScope>(
        find.byKey(const Key('legacyRescuePopScope')),
      );
      expect(scope.canPop, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('no removed control exists on the backup screen', (tester) async {
    _grantCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
      onReveal: (_) async =>
          Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase(hasPassphrase: true)]),
    );
    await _pump(tester, _screen(rescue: port));
    await _tap(tester, find.text('SHOW RECOVERY PHRASE'));

    final texts = _visibleTexts(tester).join('\n').toLowerCase();
    for (final removed in [
      'label',
      'export',
      'verify',
      'copy',
      'clipboard',
      'attest',
      'next step',
      'check storage again',
      'hex',
      'raw seed',
      'cbc',
    ]) {
      expect(texts, isNot(contains(removed)), reason: removed);
    }
    expect(find.text('Back up your recovery phrases'), findsOneWidget);
  });

  testWidgets('a revealed phrase is hidden when protection is refused', (
    tester,
  ) async {
    // The platform reports the capture flag was not set, so the phrase must
    // stay hidden and the screen says why.
    _refuseCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
    );
    await _pump(tester, _screen(rescue: port));

    await _tap(tester, find.text('SHOW RECOVERY PHRASE'));

    expect(find.text('SEED WORDS'), findsNothing);
    expect(
      find.text(
        'Screen protection is unavailable, so the recovery phrase '
        'stays hidden.',
      ),
      findsOneWidget,
    );
    expect(find.text('TRY AGAIN'), findsOneWidget);
  });

  testWidgets('the phrase is outside the semantics tree', (tester) async {
    _grantCaptureProtection();
    final semantics = tester.ensureSemantics();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
    );
    await _pump(tester, _screen(rescue: port));

    await _tap(tester, find.text('SHOW RECOVERY PHRASE'));

    expect(find.text('SEED WORDS'), findsOneWidget, reason: 'painted');
    expect(find.bySemanticsLabel('SEED WORDS'), findsNothing);
    semantics.dispose();
  });

  // The lifecycle state is binding-global and outlives a single test: each
  // shape of leaving the foreground is covered on its own port, and the
  // foreground is restored even when an expectation fails, so a later test is
  // never mounted behind the veil of this one.
  for (final background in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    testWidgets(
      '${background.name} hides the phrases and resuming asks again',
      (tester) async {
        _grantCaptureProtection();
        final port = FakeLegacyRescueRepository(
          onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
          onReveal: (_) async =>
              Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
        );
        await _pump(tester, _screen(rescue: port));
        await _tap(tester, find.text('SHOW RECOVERY PHRASE'));
        expect(find.text('SEED WORDS'), findsOneWidget);

        try {
          tester.binding.handleAppLifecycleStateChanged(background);
          await _settle(tester);

          expect(
            find.text('SEED WORDS'),
            findsNothing,
            reason: '${background.name} ends the reveal',
          );
          expect(find.byKey(const Key('legacyRescueVeil')), findsOneWidget);
          expect(port.closeCalls, 1, reason: 'the session ended once');

          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await _settle(tester);

          expect(find.text('SEED WORDS'), findsNothing);
          expect(find.text('SHOW RECOVERY PHRASE'), findsOneWidget);
          expect(port.openCalls, 2);
        } finally {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await _settle(tester);
        }
      },
    );
  }

  testWidgets(
    'mounting in the background admits nothing until the foreground',
    (tester) async {
      // The bootstrap awaits the probe before mounting: the notification that
      // would have veiled a mounted screen was dispatched before this one
      // existed, so the current state is what must keep the session closed.
      final port = FakeLegacyRescueRepository(
        onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
      );
      try {
        await _pumpInBackground(tester, _screen(rescue: port));

        expect(port.openCalls, 0, reason: 'no admission behind the veil');
        expect(port.closeCalls, 0, reason: 'there was no session to end');
        expect(find.byKey(const Key('legacyRescueVeil')), findsOneWidget);
        expect(_barTitle('Enter your PIN'), findsNothing);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await _settle(tester);

        expect(find.byKey(const Key('legacyRescueVeil')), findsNothing);
        expect(port.openCalls, 1, reason: 'the foreground admits exactly once');
        expect(_barTitle('Enter your PIN'), findsOneWidget);
      } finally {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await _settle(tester);
      }
    },
  );

  testWidgets('removing the screen ends its session exactly once', (
    tester,
  ) async {
    _grantCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
    );
    await _pump(tester, _screen(rescue: port));
    expect(port.openCalls, 1);
    expect(port.closeCalls, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);

    expect(port.closeCalls, 1, reason: 'the screen revokes its own session');
    await _settle(tester);
    expect(port.closeCalls, 1, reason: 'nothing closes it a second time');
  });

  testWidgets('a stale phrase handle paints no words', (tester) async {
    _grantCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
      onReveal: (_) async =>
          Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase(isCurrent: false)]),
    );
    await _pump(tester, _screen(rescue: port));

    await _tap(tester, find.text('SHOW RECOVERY PHRASE'));

    // The card is open behind confirmed capture protection, but the handle
    // belongs to a rescue that already closed, so it paints nothing.
    expect(port.revealCalls, 1);
    expect(find.text('HIDE RECOVERY PHRASE'), findsOneWidget);
    expect(find.text('SEED WORDS'), findsNothing);
  });

  testWidgets('the title is a header and the controls are tappable by name', (
    tester,
  ) async {
    _grantCaptureProtection();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 1)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
    );
    await _pump(tester, _screen(rescue: port));

    expect(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.header == true,
      ),
      findsOneWidget,
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets('the retry title is a heading', (tester) async {
    final semantics = tester.ensureSemantics();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => const Err(LegacyRescueStoreUnreadableFailure()),
    );
    await _pump(tester, _screen(rescue: port));

    expect(
      tester.getSemantics(find.text('Your wallets could not be read')),
      isSemantics(isHeader: true),
    );
    semantics.dispose();
  });

  testWidgets('the PIN gate meets the accessibility guidelines', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(pinRequired: true)),
    );
    await _pump(tester, _screen(rescue: port));
    expect(_barTitle('Enter your PIN'), findsOneWidget);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('the retry state meets the accessibility guidelines', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => const Err(LegacyRescueStoreUnreadableFailure()),
    );
    await _pump(tester, _screen(rescue: port));
    expect(find.text('TRY AGAIN'), findsOneWidget);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('the support-only screen has a heading and meets the '
      'accessibility guidelines', (tester) async {
    final semantics = tester.ensureSemantics();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => const Ok(LegacyRescueBlocked()),
    );
    await _pump(tester, _screen(rescue: port));

    expect(
      tester.getSemantics(find.text('Do not uninstall this app')),
      isSemantics(isHeader: true),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('the startup retry screen has a heading and meets the '
      'accessibility guidelines', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      LegacyRescueRetryView(
        onRetry: () {},
        onContactSupport: (_, {String? message}) {},
      ),
    );

    expect(
      tester.getSemantics(find.text('Your wallets could not be read')),
      isSemantics(isHeader: true),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('a backup with an unreadable wallet meets the accessibility '
      'guidelines', (tester) async {
    _grantCaptureProtection();
    final semantics = tester.ensureSemantics();
    final port = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 2)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
    )..unreadableWallets = 1;
    await _pump(tester, _screen(rescue: port));

    expect(
      find.bySemanticsLabel(
        'The recovery phrase of this wallet could not be read.',
      ),
      findsOneWidget,
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('a phrase handle of another type paints nothing', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (ctx) {
          context = ctx;
          return const SizedBox.shrink();
        },
      ),
    );

    final widget = legacyRescuePhraseViewer(context, FakeLegacyRescuePhrase());

    expect(widget, isA<SizedBox>());
  });

  testWidgets('pins primary action at the bottom in incomplete backup, '
      'unavailable and terminal states', (tester) async {
    tester.view.physicalSize = const Size(360, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // Incomplete backup state: support button pinned outside scroll view.
    _grantCaptureProtection();
    final incompletePort = FakeLegacyRescueRepository(
      onOpen: () async => Ok(legacyRescueReady(seedCount: 2)),
      onReveal: (_) async => Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()]),
    )..unreadableWallets = 1;
    await _pump(tester, _screen(rescue: incompletePort));
    final backupSupport = find.byType(BullSupportButton);
    expect(backupSupport, findsOneWidget);
    expect(
      find.ancestor(
        of: backupSupport,
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );
    final backupRect = tester.getRect(backupSupport);
    expect(backupRect.bottom, 360 - BullSpacing.md);
    expect(backupRect.left, 24);
    expect(backupRect.right, 360 - 24);

    // Unavailable state: retry + support pinned outside scroll view.
    await tester.pumpWidget(const SizedBox.shrink());
    final unavailablePort = FakeLegacyRescueRepository(
      onOpen: () async => const Err(LegacyRescueStoreUnreadableFailure()),
    );
    await _pump(tester, _screen(rescue: unavailablePort));
    final retryButton = find.ancestor(
      of: find.text('TRY AGAIN'),
      matching: find.byType(BullButton),
    );
    expect(retryButton, findsOneWidget);
    expect(
      find.ancestor(
        of: retryButton,
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );
    final retryRect = tester.getRect(retryButton);
    expect(retryRect.left, 24);
    expect(retryRect.right, 360 - 24);

    // Terminal state: support button pinned outside scroll view.
    await tester.pumpWidget(const SizedBox.shrink());
    final terminalPort = FakeLegacyRescueRepository(
      onOpen: () async => const Ok(LegacyRescueBlocked()),
    );
    await _pump(tester, _screen(rescue: terminalPort));
    final terminalSupport = find.byType(BullSupportButton);
    expect(terminalSupport, findsOneWidget);
    expect(
      find.ancestor(
        of: terminalSupport,
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );
    final terminalRect = tester.getRect(terminalSupport);
    expect(terminalRect.bottom, 360 - BullSpacing.md);
    expect(terminalRect.left, 24);
    expect(terminalRect.right, 360 - 24);
  });
}
