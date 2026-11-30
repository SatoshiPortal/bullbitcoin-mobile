import 'dart:convert' show jsonEncode;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:convert/convert.dart' show hex;
import 'package:flutter/rendering.dart';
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

  /// One rescued mnemonic whose stored passphrase is [passphrase].
  ///
  /// The fingerprint is derived from the same passphrase, so the record the
  /// rescue hands back is readable; every value here is synthetic.
  Future<LegacySeed> rescuedMnemonic(
    WidgetTester tester, {
    required String passphrase,
  }) async {
    final seed = await tester.runAsync(
      () => rescueOne(
        value: jsonEncode({
          'runtimeType': 'mnemonic',
          'mnemonicWords': words,
          'passphrase': passphrase,
        }),
        fingerprint: fingerprintOfWords(words, passphrase: passphrase),
      ),
    );
    if (seed == null) fail('the rescue returned no seed');
    return seed;
  }

  /// What the sealed renderer was handed, read through the package's own
  /// private renderer and never through a getter a host could use.
  String paintedPassphraseOf(WidgetTester tester) {
    final text = debugPaintedTextOf(
      tester.element(find.byType(PaintedPassphrase)),
    );
    if (text == null) fail('the passphrase was not painted');
    return text;
  }

  /// The visible mark one ordinary space is painted as.
  const spaceMark = '\u00b7';

  /// Non-transparent pixels painted inside [key], through the real renderer.
  Future<int> inkPixelsOf(WidgetTester tester, Key key) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1));
    if (image == null) fail('the sealed view was not painted');
    final data = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    if (data == null) {
      image.dispose();
      fail('the sealed view produced no pixels');
    }
    final bytes = data.buffer.asUint8List();
    var ink = 0;
    for (var index = 3; index < bytes.length; index += 4) {
      if (bytes[index] != 0) ink++;
    }
    image.dispose();
    return ink;
  }

  testWidgets('a passphrase of spaces paints visible ink', (tester) async {
    const passphrase = '   ';
    const key = ValueKey('sealed-view');
    final seed = await rescuedMnemonic(tester, passphrase: passphrase);

    Future<int> paintedInk(bool showPassphrase) async {
      await tester.pumpWidget(
        host(
          RepaintBoundary(
            key: key,
            child: LegacySeedView(seed: seed, showPassphrase: showPassphrase),
          ),
        ),
      );
      await tester.pump();
      return inkPixelsOf(tester, key);
    }

    // The only difference between the two frames is the painted passphrase,
    // with no label and no copy, so extra ink is the three marks themselves.
    final wordsOnly = await paintedInk(false);
    final withPassphrase = await paintedInk(true);

    expect(
      withPassphrase,
      greaterThan(wordsOnly),
      reason:
          'three spaces used to paint nothing, so they could not be counted',
    );
    expect(
      find.descendant(
        of: find.byType(ExcludeSemantics),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(ExcludeSemantics),
        matching: find.byType(RichText),
      ),
      findsNothing,
    );
  });

  testWidgets('every ordinary space in the passphrase is painted as a dot', (
    tester,
  ) async {
    const passphrase = ' prototype-passphrase-not-a-secret  ';
    final seed = await rescuedMnemonic(tester, passphrase: passphrase);

    await tester.pumpWidget(
      host(LegacySeedView(seed: seed, showPassphrase: true)),
    );

    // One leading and two trailing U+0020, each of them countable.
    expect(
      paintedPassphraseOf(tester),
      '${spaceMark}prototype-passphrase-not-a-secret$spaceMark$spaceMark',
    );
    expect(find.byType(PaintedPassphrase), findsOneWidget);
    // Nothing readable carries the value, marked or not.
    expect(
      find.textContaining('prototype-passphrase', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('a passphrase made only of spaces is painted one dot each', (
    tester,
  ) async {
    const passphrase = '   ';
    final seed = await rescuedMnemonic(tester, passphrase: passphrase);

    await tester.pumpWidget(
      host(LegacySeedView(seed: seed, showPassphrase: true)),
    );

    expect(paintedPassphraseOf(tester), '$spaceMark$spaceMark$spaceMark');
  });

  testWidgets('a passphrase without a space is painted unchanged', (
    tester,
  ) async {
    const passphrase = 'correcthorse';
    final seed = await rescuedMnemonic(tester, passphrase: passphrase);

    await tester.pumpWidget(
      host(LegacySeedView(seed: seed, showPassphrase: true)),
    );

    expect(paintedPassphraseOf(tester), passphrase);
    expect(
      find.textContaining('correcthorse', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('only U+0020 is marked; tab, no-break space and newline stay', (
    tester,
  ) async {
    const passphrase = ' \t\u00a0\n ';
    final seed = await rescuedMnemonic(tester, passphrase: passphrase);

    await tester.pumpWidget(
      host(LegacySeedView(seed: seed, showPassphrase: true)),
    );

    expect(paintedPassphraseOf(tester), '$spaceMark\t\u00a0\n$spaceMark');
  });

  testWidgets('the host copy explains the mark outside the seal', (
    tester,
  ) async {
    const passphrase = 'one two  three';
    const hint = 'Each $spaceMark marks one space to type.';
    final seed = await rescuedMnemonic(tester, passphrase: passphrase);

    await tester.pumpWidget(
      host(
        LegacySeedView(
          seed: seed,
          showPassphrase: true,
          passphraseSpaceHint: hint,
        ),
      ),
    );

    expect(
      paintedPassphraseOf(tester),
      'one${spaceMark}two$spaceMark${spaceMark}three',
    );
    // The copy is visible and the only sealed block still excludes semantics.
    expect(find.text(hint), findsOneWidget);
    expect(find.byType(ExcludeSemantics), findsOneWidget);
    expect(find.textContaining('one two', findRichText: true), findsNothing);

    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(hint), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('three')), findsNothing);
    semantics.dispose();
  });

  testWidgets('the hint stays away when the passphrase holds no space', (
    tester,
  ) async {
    const passphrase = 'correcthorse';
    const hint = 'Each $spaceMark marks one space to type.';
    final seed = await rescuedMnemonic(tester, passphrase: passphrase);

    await tester.pumpWidget(
      host(
        LegacySeedView(
          seed: seed,
          showPassphrase: true,
          passphraseSpaceHint: hint,
        ),
      ),
    );

    expect(paintedPassphraseOf(tester), passphrase);
    expect(find.text(hint), findsNothing);
  });

  testWidgets('without host copy the marks are still painted', (tester) async {
    const passphrase = 'one two';
    final seed = await rescuedMnemonic(tester, passphrase: passphrase);

    await tester.pumpWidget(
      host(
        LegacySeedView(
          seed: seed,
          showPassphrase: true,
          passphraseSpaceHint: '',
        ),
      ),
    );

    // Countable spaces do not depend on the copy being supplied.
    expect(paintedPassphraseOf(tester), 'one${spaceMark}two');
    expect(find.byType(ExcludeSemantics), findsOneWidget);
  });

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
