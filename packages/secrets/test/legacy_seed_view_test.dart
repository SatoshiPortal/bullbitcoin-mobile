import 'dart:convert' show jsonEncode;
import 'dart:typed_data';

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:convert/convert.dart' show hex;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:secrets/src/widgets/painted_text.dart'
    show
        PaintedMnemonic,
        PaintedPassphrase,
        PaintedSeedHex,
        PaintedWord,
        debugPaintedTextOf;

/// The sealed display for a rescued seed: words reach pixels, never a caller.
void main() {
  const words = [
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

  String fingerprintOfWords(List<String> words, {String passphrase = ''}) {
    final seed = Mnemonic.fromWords(
      words: words,
      language: Language.english,
      passphrase: passphrase,
    ).seed;
    return hex.encode(Bip32Keys.fromSeed(Uint8List.fromList(seed)).fingerprint);
  }

  String fingerprintOfBytes(List<int> bytes) =>
      hex.encode(Bip32Keys.fromSeed(Uint8List.fromList(bytes)).fingerprint);

  Widget host(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: child),
  );

  Future<LegacySeed> rescueOne({
    required String value,
    required String fingerprint,
  }) async {
    final transport = FakeLegacyRescueTransport()
      ..seeds = {'seed_$fingerprint': value};
    final admission = await openLegacyRescueForTest(transport);
    final rescue = switch (admission) {
      Ok(:final value) => (value as LegacyRescueReady).rescue,
      Err(:final failure) => fail('unexpected failure ${failure.runtimeType}'),
    };
    final authorized = await rescue.authorize('1234');
    if (authorized case Err(:final failure)) {
      fail('unexpected failure ${failure.runtimeType}');
    }
    final entries = switch (await rescue.read()) {
      Ok(:final value) => value,
      Err(:final failure) => fail('unexpected failure ${failure.runtimeType}'),
    };
    return entries.single as LegacySeed;
  }

  testWidgets('the words are painted and stay out of semantics', (
    tester,
  ) async {
    final seed = await tester.runAsync(
      () => rescueOne(
        value: jsonEncode({
          'runtimeType': 'mnemonic',
          'mnemonicWords': words,
          'passphrase': 'correct horse',
        }),
        fingerprint: fingerprintOfWords(words, passphrase: 'correct horse'),
      ),
    );

    await tester.pumpWidget(
      host(
        LegacySeedView(
          seed: seed!,
          showPassphrase: true,
          passphraseLabel: 'Passphrase',
        ),
      ),
    );

    expect(find.byType(PaintedMnemonic), findsOneWidget);
    expect(find.byType(PaintedPassphrase), findsOneWidget);
    expect(find.byType(PaintedWord), findsNothing);
    // The passphrase label is copy, not a secret; the words themselves are not
    // in the tree, so no semantics finder can read them.
    expect(find.byType(ExcludeSemantics), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('abandon')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('correct horse')), findsNothing);
    semantics.dispose();
  });

  testWidgets('a raw-bytes seed is painted as sealed hex, never in semantics', (
    tester,
  ) async {
    final bytes = List.generate(32, (index) => index);
    final expectedHex = hex.encode(bytes);
    final seed = await tester.runAsync(
      () => rescueOne(
        value: jsonEncode({'runtimeType': 'bytes', 'bytes': bytes}),
        fingerprint: fingerprintOfBytes(bytes),
      ),
    );

    await tester.pumpWidget(
      host(LegacySeedView(seed: seed!, bytesLabel: 'Raw seed (hex)')),
    );

    // The value is the wallet's recovery path, so it is painted and not
    // replaced by a "contact support" placeholder.
    expect(find.byType(PaintedSeedHex), findsOneWidget);
    expect(find.byType(PaintedMnemonic), findsNothing);
    expect(find.text('Raw seed (hex)'), findsOneWidget);
    // What is on screen is the lowercase hex of the stored bytes: the test
    // reads the painted text through the package's own private renderer, not
    // through any getter the host could use.
    expect(
      debugPaintedTextOf(tester.element(find.byType(PaintedSeedHex))),
      expectedHex,
    );

    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp(expectedHex)), findsNothing);
    expect(find.bySemanticsLabel(RegExp('[0-9a-f]{16}')), findsNothing);
    semantics.dispose();
  });

  testWidgets('a closed rescue stops rendering its handles', (tester) async {
    final bytes = List.generate(32, (index) => index);
    final (seed, rescue) = await tester.runAsync(() async {
      final transport = FakeLegacyRescueTransport()
        ..seeds = {
          'seed_${fingerprintOfBytes(bytes)}': jsonEncode({
            'runtimeType': 'bytes',
            'bytes': bytes,
          }),
        };
      final admission = await openLegacyRescueForTest(transport);
      final rescue = switch (admission) {
        Ok(:final value) => (value as LegacyRescueReady).rescue,
        Err(:final failure) => fail(
          'unexpected failure ${failure.runtimeType}',
        ),
      };
      final _ = await rescue.authorize('1234');
      final entries = switch (await rescue.read()) {
        Ok(:final value) => value,
        Err(:final failure) => fail(
          'unexpected failure ${failure.runtimeType}',
        ),
      };
      return (entries.single as LegacySeed, rescue);
    }) as (LegacySeed, LegacyRescue);

    await tester.pumpWidget(
      host(LegacySeedView(seed: seed, bytesLabel: 'Raw seed (hex)')),
    );
    expect(find.byType(PaintedSeedHex), findsOneWidget);
    expect(find.text('Raw seed (hex)'), findsOneWidget);

    await tester.runAsync(rescue.close);
    await tester.pumpWidget(
      host(LegacySeedView(seed: seed, bytesLabel: 'Raw seed (hex)')),
    );

    // A stale handle renders neither the value nor its label.
    expect(find.byType(PaintedSeedHex), findsNothing);
    expect(find.text('Raw seed (hex)'), findsNothing);
    expect(find.byType(SizedBox), findsOneWidget);
  });
}
