import 'dart:convert' show jsonEncode;
import 'dart:ui' show Tristate;

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:convert/convert.dart' show hex;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/testing.dart';
import 'package:startup/testing.dart';

import 'fakes.dart';

/// The `no_screenshot` plugin flips the OS capture flag through this channel.
const _privacyChannel = MethodChannel('com.flutterplaza.no_screenshot_methods');

/// Synthetic twelve-word phrase; a fixture, never a real secret.
const _words = [
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'about',
];

/// A second synthetic phrase, a published BIP39 test vector, so two wallets
/// list distinct seeds while sharing one fixture passphrase.
const _otherWords = [
  'legal',
  'winner',
  'thank',
  'year',
  'wave',
  'sausage',
  'worth',
  'useful',
  'legal',
  'winner',
  'thank',
  'yellow',
];

/// A passphrase whose spaces and literal dot a painted encoding used to blur.
const _passphrase = 'a\u00b7 b';

String _fingerprintOf(List<String> words, String passphrase) {
  final seed = Mnemonic.fromWords(
    words: words,
    language: Language.english,
    passphrase: passphrase,
  ).seed;
  return hex.encode(Bip32Keys.fromSeed(Uint8List.fromList(seed)).fingerprint);
}

Future<void> _settle(WidgetTester tester) async {
  for (var index = 0; index < 12; index++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _settle(tester);
}

/// Records every clipboard write the platform received.
List<String> _mockClipboard(WidgetTester tester) {
  final writes = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return writes;
}

/// The rescue screen wired to the real viewer and the real adapter over the
/// package's fake native transport, so the passphrase path is the shipped one.
Widget _screen(LegacyRescuePort rescue) => LegacyRescueScreen(
  rescue: rescue,
  labelsSnapshot: FakeLabelsSnapshotPort(),
  labelsSave: FakeLabelsSavePort(),
  labelsVerify: FakeLabelsVerifyPort(),
  secretViewer: legacyRescueSecretViewer,
  onContactSupport: (_, {String? message}) {},
);

/// One mnemonic wallet whose stored passphrase is [_passphrase].
MapEntry<String, String> _wallet(List<String> words) => MapEntry(
  'seed_${_fingerprintOf(words, _passphrase)}',
  jsonEncode({
    'runtimeType': 'mnemonic',
    'mnemonicWords': words,
    'passphrase': _passphrase,
  }),
);

LegacyRescueAdapter _adapter(FakeLegacyRescueTransport transport) =>
    LegacyRescueAdapter(
      open: ({cancellation}) =>
          openLegacyRescueForTest(transport, cancellation: cancellation),
    );

FakeLegacyRescueTransport _transport(List<List<String>> wallets) =>
    FakeLegacyRescueTransport()
      ..preparation = const LegacyPreparation(
        format: LegacyStoreFormat.cbc,
        pinRequired: false,
        seedCount: 1,
        retryAfter: Duration.zero,
      )
      ..seeds = Map.fromEntries(wallets.map(_wallet));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_privacyChannel, (call) async => true);
    // The protection controller is a process-wide singleton: drain it to a
    // known baseline before each screen mounts.
    for (var index = 0; index < 100; index++) {
      await ScreenCaptureProtection.instance.release();
    }
  });

  testWidgets('the rescue screen copies the exact passphrase it shows', (
    tester,
  ) async {
    tester.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    final writes = _mockClipboard(tester);

    await tester.pumpWidget(_screen(_adapter(_transport([_words]))));
    await _settle(tester);

    await _tap(tester, find.text('Show recovery phrase and passphrase').first);

    // The host resolves the localized action from the startup ARBs.
    expect(find.text('Copy passphrase'), findsOneWidget);
    expect(
      tester.takeException(),
      isNull,
      reason: 'the card must not overflow',
    );

    await _tap(tester, find.text('Copy passphrase'));
    expect(writes, [_passphrase]);
    expect(find.text('Copied to clipboard'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The toast owns a dismissal timer; let it finish inside the test.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    await tester.pump();
  });

  testWidgets('the production screen names the copy action to a reader', (
    tester,
  ) async {
    tester.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    final semantics = tester.ensureSemantics();
    final writes = _mockClipboard(tester);
    try {
      await tester.pumpWidget(_screen(_adapter(_transport([_words]))));
      await _settle(tester);
      await _tap(
        tester,
        find.text('Show recovery phrase and passphrase').first,
      );

      // The copy action is the only way to obtain the passphrase here, so it
      // must be reachable by name, not only by tapping a pixel.
      final copy = find.bySemanticsLabel('Copy passphrase');
      expect(copy, findsOneWidget);
      final data = tester.getSemantics(copy).getSemanticsData();
      expect(data.label, 'Copy passphrase');
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isEnabled, Tristate.isTrue);

      final size = tester.getSize(
        find.ancestor(
          of: find.text('Copy passphrase'),
          matching: find.byType(BullButton),
        ),
      );
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));

      // The sealed material itself stays out: neither the words nor the
      // passphrase label reach the semantics tree.
      expect(find.bySemanticsLabel(RegExp('abandon')), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(_passphrase))),
        findsNothing,
      );
      expect(find.bySemanticsLabel('Passphrase'), findsNothing);

      // A reader's tap is the same action as a finger's.
      tester.semantics.tap(find.semantics.byLabel('Copy passphrase'));
      await _settle(tester);
      expect(writes, [_passphrase]);

      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      await tester.pump();
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('an engaged copy cannot outlive a permission another card loses', (
    tester,
  ) async {
    tester.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    final writes = _mockClipboard(tester);

    await tester.pumpWidget(
      _screen(_adapter(_transport([_words, _otherWords]))),
    );
    await _settle(tester);

    final showButtons = find.text('Show recovery phrase and passphrase');
    expect(showButtons, findsNWidgets(2));

    // Card A reveals and its copy action is the one a tap is about to reach.
    await _tap(tester, showButtons.first);
    final copyA = find.ancestor(
      of: find.text('Copy passphrase'),
      matching: find.byType(BullButton),
    );
    expect(copyA, findsOneWidget);
    final engaged = tester.widget<BullButton>(copyA).onPressed;

    // Card B asks for capture protection again and the platform refuses, which
    // revokes the permission A's still-mounted button was built under.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _privacyChannel,
      (call) async => false,
    );
    await tester.ensureVisible(showButtons.last);
    await tester.pump();
    await tester.tap(showButtons.last);
    // The refused pass settles before the next frame; the tap below is the one
    // that was already engaged, so no rebuild refreshes its callback.
    expect(
      ScreenCaptureProtection.instance.permitsSecret,
      isFalse,
      reason: 'the refused pass through B revokes the permission',
    );

    engaged();
    await tester.pump();
    expect(
      writes,
      isEmpty,
      reason: 'a permission lost after the build stops the copy',
    );
    expect(find.text('Copied to clipboard'), findsNothing);

    // The permission comes back through an explicit retry, and the same screen
    // copies again: the predicate guards delivery, it does not disable copying.
    // Card A's still-open phrase is drawn again with the permission, so both
    // open cards offer their action once the screen may show secrets.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _privacyChannel,
      (call) async => true,
    );
    await _tap(tester, find.text('Try again').last);
    expect(find.text('Copy passphrase'), findsNWidgets(2));
    await _tap(tester, find.text('Copy passphrase').last);
    expect(writes, [_passphrase]);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    await tester.pump();
  });
}
