import 'dart:async';

import 'package:bip85/bip85.dart' show Bip85Localizations;
import 'package:bip85/src/bip85_derivation_sheet.dart';
import 'package:bip85/src/bip85_home_view.dart';
import 'package:bip85/src/domain/manage_bip85_usecase.dart';
import 'package:bip85/src/presentation/bip85_cubit.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/bip85.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

/// The `no_screenshot` plugin flips the OS capture flag through this channel.
const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

/// A published test fixture, never production material.
const _entropy = 'a1b2c3d4e5f60718293a4b5c6d7e8f90';
const _copiedMessage = 'Copied to clipboard';
const _copyActionLabel = 'Copy derived entropy';
const _detailsLinkText = 'Details';
const _privacyUnavailableMessage =
    'Screen protection could not be turned on, so this secret stays hidden.';

typedef _Revealed =
    Result<List<({Bip85Derivation derivation, String entropy})>, SecretFailure>;

class _Derivation extends Fake implements Bip85Derivation {
  @override
  String get path => "128169'/16'/0'";

  @override
  String? get alias => null;

  @override
  Bip85Status get status => Bip85Status.active;

  @override
  Bip85Application get application => Bip85Application.hex;

  @override
  int get index => 0;

  @override
  String get parentFingerprint => '0a1b2c3d';
}

class _Derivations extends Fake implements Bip85Derivations {
  @override
  Future<_Revealed> reveal(Fingerprint parent) async =>
      Ok([(derivation: _Derivation(), entropy: _entropy)]);
}

class _Inventory extends Fake implements WalletInventory {
  @override
  Future<Result<WalletSelection, SecretFailure>> walletsForNetwork(
    Network network,
  ) async => Ok(
    walletSelectionForTesting([
      walletRegistrationForTesting(
        id: 'wallet-a',
        network: BitcoinNetwork.mainnet,
        isDefault: true,
        masterFingerprint: Fingerprint('0a1b2c3d'),
      ),
    ]),
  );
}

class _Preferences extends Fake implements ActiveEnvironmentReader {
  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => const Ok(Environment.mainnet);
}

Widget _app(Bip85EntropyCubit Function() createCubit) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: [
    ...Bip85Localizations.localizationsDelegates,
    ...bullUiLocalizationsDelegates,
  ],
  supportedLocales: Bip85Localizations.supportedLocales,
  home: Bip85HomeView(createCubit: createCubit),
);

/// A BIP85 child is copied from a row long-press or a button inside its detail
/// sheet on a screen whose capture permission can be taken back. A tap is
/// recognised on release and the clipboard write starts after the touch, so
/// the permission the screen showed when the finger went down is not the one
/// in force when the secret is written, and a copy can even wait for an
/// earlier one to finish. The write must therefore be decided by the
/// permission at the moment it happens, not at the moment it was asked for.
///
/// One test, because `Bip85Clipboard` keeps its queue and timer in static state
/// for the whole process: a second test in the same file would start from a
/// queue completed in the previous test's fake-async zone and never resume.
void main() {
  final controller = ScreenCaptureProtection.instance;
  final writes = <String?>[];
  var clipboard = '';
  Completer<void>? holdWrite;
  var answer = true;

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          if (call.method != 'screenshotOff') return true;
          return answer;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          switch (call.method) {
            case 'Clipboard.setData':
              final text = (call.arguments as Map)['text'] as String?;
              writes.add(text);
              if (holdWrite case final pending?) await pending.future;
              clipboard = text ?? '';
              return null;
            case 'Clipboard.getData':
              return {'text': clipboard};
          }
          return null;
        });

    writes.clear();
    clipboard = '';
    holdWrite = null;
    answer = true;

    // The controller is a process-wide singleton: normalise it before the test.
    for (var i = 0; i < 100; i++) {
      await controller.release();
    }
    controller.enabledByUser = true;
    await pumpEventQueue();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  /// Pumps until [finder] is on screen.
  Future<void> waitForWidget(
    WidgetTester tester,
    Finder finder,
    String failureMessage,
  ) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump();
      if (finder.evaluate().isNotEmpty) return;
    }
    fail(failureMessage);
  }

  /// Mounts the page and waits for capture blocking to be confirmed.
  Future<void> mount(WidgetTester tester, {Stream<bool>? lockChanges}) async {
    final usecase = ManageBip85Usecase(
      _Derivations(),
      _Inventory(),
      _Preferences(),
    );
    await tester.pumpWidget(
      _app(
        () => Bip85EntropyCubit(
          usecase,
          lockChanges ?? const Stream<bool>.empty(),
        ),
      ),
    );
    await waitForWidget(
      tester,
      find.text(_detailsLinkText),
      'the BIP85 child never reached the screen',
    );
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  /// Settles a pass whose answer is [permitted] and returns what it published.
  ///
  /// [pump] runs the frame that follows the settled pass; refusing it leaves a
  /// widget the permission just hid still built, which is how a tap already in
  /// progress reaches it.
  Future<bool> publish(
    WidgetTester tester, {
    required bool permitted,
    bool pump = true,
  }) async {
    answer = permitted;
    final verdict = await controller.resync();
    if (pump) await settle(tester);
    expect(controller.permitsSecret, permitted);
    return verdict;
  }

  /// Lets a copy made before the assertions expire, so no clipboard timer
  /// outlives the test whatever the outcome was.
  Future<void> drainCopies(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
  }

  testWidgets('a BIP85 child is written to the clipboard only while capture '
      'blocking holds', (tester) async {
    await mount(tester);

    // Long-pressing the row hyperlink copies only the non-secret path, never
    // secret entropy.
    await tester.longPress(find.text(_detailsLinkText));
    await settle(tester);
    expect(writes, ["128169'/16'/0'"]);
    expect(writes, isNot(contains(_entropy)));
    expect(find.text(_copiedMessage), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(_copiedMessage), findsNothing);
    writes.clear();

    // Tapping Details opens the privacy-gated detail bottom sheet.
    await tester.tap(find.text(_detailsLinkText));
    await tester.pumpAndSettle();
    final copyButton = find.bySemanticsLabel(_copyActionLabel);
    await waitForWidget(
      tester,
      copyButton,
      'the BIP85 detail sheet never rendered its copy button',
    );

    // A copy made while the permission holds writes the secret and says so.
    await tester.tap(copyButton);
    await settle(tester);
    expect(writes, [_entropy]);
    expect(find.text(_copiedMessage), findsOneWidget);

    // Let that notice expire: the same message must not be read as the verdict
    // of the copy below.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(_copiedMessage), findsNothing);

    // The finger goes down while the screen is protected.
    final down = await tester.startGesture(tester.getCenter(copyButton));

    // A later pass reports that capture is no longer blocked. The gate is told
    // at once, but the frame that would hide the button is deferred until the
    // finger is up, so the release still reaches the button.
    expect(await publish(tester, permitted: false, pump: false), isFalse);
    expect(
      copyButton,
      findsOneWidget,
      reason: 'no frame has hidden the button the finger is already on',
    );
    await down.up();
    await settle(tester);

    final writtenAfterRevocation = List<String?>.of(writes);
    final claimedSuccess = find.text(_copiedMessage).evaluate().isNotEmpty;
    expect(
      writtenAfterRevocation,
      [_entropy],
      reason:
          'an unprotected screen must not write its secret to the clipboard',
    );
    expect(
      claimedSuccess,
      isFalse,
      reason: 'a copy that was not made must not claim success',
    );
    expect(
      copyButton,
      findsNothing,
      reason: 'the next frame hides the detail sheet behind the privacy gate',
    );
    // The detail sheet closes when protection is revoked so stale entropy and
    // callbacks from a disposed Cubit cannot outlive revocation.
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Bip85DerivationSheet), findsNothing);
    expect(find.text(_privacyUnavailableMessage), findsWidgets);

    // The secret copied while the screen was protected still expires: the
    // refused copy wrote nothing and did not disturb that pending clear.
    await drainCopies(tester);
    expect(clipboard, isEmpty);

    // A confirmed pass lets the user reopen the detail sheet from fresh state.
    expect(await publish(tester, permitted: true), isTrue);
    await waitForWidget(
      tester,
      find.text(_detailsLinkText),
      'the BIP85 list never recovered after permission returned',
    );
    await tester.tap(find.text(_detailsLinkText));
    await settle(tester);
    await waitForWidget(
      tester,
      copyButton,
      'the reopened BIP85 detail sheet never showed the copy button',
    );
    await tester.pump(const Duration(milliseconds: 300));
    writes.clear();

    // The first copy holds the queue: its write has started but not returned.
    holdWrite = Completer<void>();
    await tester.tap(copyButton);
    await settle(tester);
    expect(writes, [_entropy]);

    // The second tap is accepted while the screen is still protected, then
    // waits for the first operation to finish before writing.
    await tester.tap(copyButton);
    await settle(tester);
    expect(writes, [_entropy], reason: 'the second copy waits its turn');

    expect(await publish(tester, permitted: false), isFalse);

    final held = holdWrite;
    holdWrite = null;
    held?.complete();
    await settle(tester);
    await settle(tester);

    final writtenWhileQueued = List<String?>.of(writes);
    await drainCopies(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(
      writtenWhileQueued,
      [_entropy],
      reason:
          'the queued copy must check the permission when it starts, not '
          'when it was requested',
    );
  });

  testWidgets(
    'revoking protection while revoke confirmation is open closes both sheets',
    (tester) async {
      await mount(tester);

      await tester.tap(find.text(_detailsLinkText));
      await tester.pumpAndSettle();
      expect(find.byType(Bip85DerivationSheet), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Revoke'));
      await tester.pumpAndSettle();
      expect(find.text('Revoke this entry?'), findsOneWidget);

      // Revoke screen protection while the confirmation sheet is on top.
      expect(await publish(tester, permitted: false), isFalse);
      await tester.pumpAndSettle();

      expect(find.text('Revoke this entry?'), findsNothing);
      expect(find.byType(Bip85DerivationSheet), findsNothing);
    },
  );

  testWidgets('app lock closes an open derivation detail sheet', (
    tester,
  ) async {
    final lockChanges = StreamController<bool>.broadcast();
    addTearDown(lockChanges.close);
    await mount(tester, lockChanges: lockChanges.stream);

    await tester.tap(find.text(_detailsLinkText));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Bip85DerivationSheet), findsOneWidget);

    lockChanges.add(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(Bip85DerivationSheet), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
