import 'dart:convert' show jsonEncode;
import 'dart:typed_data';

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:convert/convert.dart' show hex;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show PaintedMnemonic;
import 'package:secrets/testing.dart' show paintedTextOf;
import 'package:legacy_rescue/src/domain/legacy_seed.dart';
import 'package:legacy_rescue/src/public/legacy_rescue.dart';
import 'package:legacy_rescue/src/testing/legacy_rescue_fixture.dart';
import 'package:legacy_rescue/src/ui/widgets/legacy_seed_view.dart';

/// The sealed display for a rescued seed: the words reach pixels and nothing
/// else, and there is no control to read them another way.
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

  /// A host with no scaffold and no theme: the view is painted text and a
  /// sealed box, and nothing else in this package needs either.
  Widget host(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: DefaultTextStyle(
      style: const TextStyle(fontSize: 16, color: Color(0xFF000000)),
      child: Center(child: child),
    ),
  );

  String mnemonicValue({String? passphrase}) => jsonEncode({
    'runtimeType': 'mnemonic',
    'mnemonicWords': words,
    'passphrase': ?passphrase,
  });

  /// Opens one rescued phrase, together with the rescue that owns its handle.
  ///
  /// The handle stays current while that rescue is open, which is what a test
  /// needs to revoke it out from under a widget that already rendered it.
  Future<(LegacySeed, LegacyRescue)> rescued(
    WidgetTester tester, {
    String? passphrase,
  }) async {
    final rescued = await tester.runAsync(() async {
      final transport = FakeLegacyRescueTransport()
        ..seeds = {
          'seed_${fingerprintOfWords(words, passphrase: passphrase ?? '')}':
              mnemonicValue(passphrase: passphrase),
        };
      final admission = await openLegacyRescueForTest(transport);
      final rescue = switch (admission) {
        Ok(:final value) => (value as LegacyStoreReadable).rescue,
        Err(:final failure) => fail(
          'unexpected failure ${failure.runtimeType}',
        ),
      };
      final seeds = switch (await rescue.reveal('1234')) {
        Ok(:final value) => value,
        Err(:final failure) => fail(
          'unexpected failure ${failure.runtimeType}',
        ),
      };
      return (seeds.seeds.single, rescue);
    });
    if (rescued == null) fail('the rescue returned no seed');
    return rescued;
  }

  /// Every string the semantics tree announces, in tree order.
  List<String> semanticsStrings(WidgetTester tester) {
    final owner = tester.binding.renderViews.first.owner?.semanticsOwner;
    if (owner == null) fail('semantics is not enabled');
    final root = owner.rootSemanticsNode;
    if (root == null) fail('there is no semantics root');
    final strings = <String>[];
    void collect(SemanticsNode node) {
      final data = node.getSemanticsData();
      strings.addAll([
        data.label,
        data.value,
        data.hint,
        data.tooltip,
        data.increasedValue,
        data.decreasedValue,
      ]);
      node.visitChildren((child) {
        collect(child);
        return true;
      });
    }

    collect(root);
    return strings;
  }

  testWidgets('the words are painted and stay out of semantics', (
    tester,
  ) async {
    final (seed, _) = await rescued(tester);

    await tester.pumpWidget(host(LegacySeedView(seed: seed)));

    expect(find.byType(PaintedMnemonic), findsOneWidget);
    // What is on screen is the stored phrase: the test reads the painted text
    // through the test-support accessor of the package that paints it, not
    // through a getter the host could use.
    expect(
      paintedTextOf(tester.element(find.byType(PaintedMnemonic))),
      words.join(Language.english.separator),
    );

    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('abandon')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('about')), findsNothing);
    for (final word in words.toSet()) {
      expect(
        find.textContaining(word, findRichText: true),
        findsNothing,
        reason: 'no readable widget carries "$word"',
      );
    }
    semantics.dispose();
  });

  testWidgets('the phrase sits inside the seal and exposes no control', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final (seed, _) = await rescued(tester);

      await tester.pumpWidget(host(LegacySeedView(seed: seed)));

      // The one widget in this tree is the seal: a reader cannot reach the
      // value, and there is nothing to tap, copy or expand.
      expect(
        find.ancestor(
          of: find.byType(PaintedMnemonic),
          matching: find.byType(ExcludeSemantics),
        ),
        findsOneWidget,
      );
      expect(
        semanticsStrings(tester).where((line) => line.isNotEmpty),
        isEmpty,
      );
      expect(find.byType(GestureDetector), findsNothing);
      expect(find.byType(RichText), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a phrase whose wallet also needs a passphrase is the same view', (
    tester,
  ) async {
    // The requirement is the card's sentence, not something this view renders:
    // the passphrase value never enters it.
    final (seed, _) = await rescued(tester, passphrase: 'correct horse');
    expect(seed.hasPassphrase, isTrue);

    await tester.pumpWidget(host(LegacySeedView(seed: seed)));

    expect(find.byType(PaintedMnemonic), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(LegacySeedView),
        matching: find.textContaining('correct horse', findRichText: true),
      ),
      findsNothing,
    );
  });

  testWidgets('a closed rescue stops rendering its handles', (tester) async {
    final (seed, rescue) = await rescued(tester);

    await tester.pumpWidget(host(LegacySeedView(seed: seed)));
    expect(find.byType(PaintedMnemonic), findsOneWidget);

    await tester.runAsync(rescue.close);
    await tester.pumpWidget(host(LegacySeedView(seed: seed)));

    // A stale handle renders neither the value nor a placeholder.
    expect(find.byType(PaintedMnemonic), findsNothing);
    expect(find.byType(SizedBox), findsOneWidget);
  });
}
