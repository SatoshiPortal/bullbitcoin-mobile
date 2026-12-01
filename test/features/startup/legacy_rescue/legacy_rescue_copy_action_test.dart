import 'dart:convert' show jsonEncode;

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:convert/convert.dart' show hex;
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

/// A passphrase whose spaces and literal dot a painted encoding used to blur.
const _passphrase = 'a\u00b7 b';

String _fingerprint(String passphrase) {
  final seed = Mnemonic.fromWords(
    words: _words,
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

    final transport = FakeLegacyRescueTransport()
      ..preparation = const LegacyPreparation(
        format: LegacyStoreFormat.cbc,
        pinRequired: false,
        seedCount: 1,
        retryAfter: Duration.zero,
      )
      ..seeds = {
        'seed_${_fingerprint(_passphrase)}': jsonEncode({
          'runtimeType': 'mnemonic',
          'mnemonicWords': _words,
          'passphrase': _passphrase,
        }),
      };
    final adapter = LegacyRescueAdapter(
      open: ({cancellation}) =>
          openLegacyRescueForTest(transport, cancellation: cancellation),
    );
    await tester.pumpWidget(_screen(adapter));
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
}
