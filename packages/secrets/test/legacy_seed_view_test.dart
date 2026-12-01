import 'dart:async';
import 'dart:convert' show jsonEncode;

import 'package:bip32_keys/bip32_keys.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:convert/convert.dart' show hex;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:secrets/src/widgets/painted_text.dart'
    show PaintedMnemonic, PaintedPassphrase, PaintedSeedHex, debugPaintedTextOf;

/// The sealed display for a rescued seed: words reach pixels, the passphrase
/// only reaches the clipboard on request.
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

  const copyLabel = 'Copy passphrase';
  const copiedMessage = 'Copied to clipboard';

  /// Astra's two colliding values: a literal middle dot beside a space.
  const dotThenSpace = 'a\u00b7 b';
  const spaceThenDot = 'a \u00b7b';

  /// A passphrase made only of ordinary spaces.
  const allSpaces = '   ';

  /// A literal backslash, a literal dot and a space, plus the whitespace that
  /// is not an ordinary space.
  const escapes = 'a\\b\u00b7 c\t\u00a0\n';

  /// Five characters each, one with a space and one without: the equal-length
  /// pair whose semantics must not differ.
  const withSpace = 'ab cd';
  const noSpace = 'abcde';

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

  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    home: Scaffold(body: Center(child: child)),
  );

  /// Opens one rescued seed, together with the rescue that owns its handle.
  ///
  /// The handle stays current while that rescue is open, which is what a test
  /// needs to revoke it out from under a widget that already rendered it.
  Future<(LegacySeed, LegacyRescue)> rescuedEntry({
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
    return (entries.single as LegacySeed, rescue);
  }

  Future<LegacySeed> rescueOne({
    required String value,
    required String fingerprint,
  }) async => (await rescuedEntry(value: value, fingerprint: fingerprint)).$1;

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

  /// A rescued mnemonic with no stored passphrase at all.
  Future<LegacySeed> rescuedWithoutPassphrase(WidgetTester tester) async {
    final seed = await tester.runAsync(
      () => rescueOne(
        value: jsonEncode({'runtimeType': 'mnemonic', 'mnemonicWords': words}),
        fingerprint: fingerprintOfWords(words),
      ),
    );
    if (seed == null) fail('the rescue returned no seed');
    return seed;
  }

  /// One rescued mnemonic and the rescue that owns its handle.
  ///
  /// The caller can close that rescue while a view built from the handle is
  /// still mounted, which is how an action outlives the material behind it.
  Future<(LegacySeed, LegacyRescue)> rescuedMnemonicWithRescue(
    WidgetTester tester, {
    required String passphrase,
  }) async {
    final rescued = await tester.runAsync(
      () => rescuedEntry(
        value: jsonEncode({
          'runtimeType': 'mnemonic',
          'mnemonicWords': words,
          'passphrase': passphrase,
        }),
        fingerprint: fingerprintOfWords(words, passphrase: passphrase),
      ),
    );
    if (rescued == null) fail('the rescue returned no seed');
    return rescued;
  }

  /// Records every clipboard write the platform received.
  late List<String> clipboardWrites;

  void mockClipboard(WidgetTester tester) {
    clipboardWrites = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardWrites.add((call.arguments as Map)['text'] as String);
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

  /// Lets a shown toast finish its entrance animation, then expire and leave.
  ///
  /// The toast owns a three-second dismissal timer and a short slide; a test
  /// that ends with it pending fails on the leftover timer.
  Future<void> settleToast(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    await tester.pump();
  }

  Widget shown(LegacySeed seed) => host(
    LegacySeedView(
      seed: seed,
      showPassphrase: true,
      passphraseLabel: 'Passphrase',
      passphraseCopyLabel: copyLabel,
      passphraseCopiedMessage: copiedMessage,
      canCopyPassphrase: () => true,
    ),
  );

  /// The same view, with the host's permission read live on every tap.
  Widget shownWhile(LegacySeed seed, bool Function() permitted) => host(
    LegacySeedView(
      seed: seed,
      showPassphrase: true,
      passphraseLabel: 'Passphrase',
      passphraseCopyLabel: copyLabel,
      passphraseCopiedMessage: copiedMessage,
      canCopyPassphrase: permitted,
    ),
  );

  testWidgets('a shown passphrase is offered for copying, never painted', (
    tester,
  ) async {
    for (final passphrase in [dotThenSpace, spaceThenDot, allSpaces, escapes]) {
      final seed = await rescuedMnemonic(tester, passphrase: passphrase);
      await tester.pumpWidget(shown(seed));
      await tester.pumpAndSettle();

      expect(find.byType(PaintedPassphrase), findsNothing, reason: passphrase);
      expect(find.byType(PaintedMnemonic), findsOneWidget);
      // No sentence about a mark to read, because there is no mark.
      expect(
        find.textContaining('marks', findRichText: true),
        findsNothing,
        reason: passphrase,
      );
      expect(
        find.textContaining(passphrase, findRichText: true),
        findsNothing,
        reason: 'the value reaches no readable widget: $passphrase',
      );
      expect(find.byType(BullButton), findsOneWidget, reason: passphrase);
      expect(find.text(copyLabel), findsOneWidget);
    }
  });

  testWidgets('the copy action is named, reachable and at least 48 dp', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final seed = await rescuedMnemonic(tester, passphrase: withSpace);
      await tester.pumpWidget(shown(seed));
      await tester.pumpAndSettle();

      final node = tester
          .getSemantics(find.bySemanticsLabel(copyLabel))
          .getSemanticsData();
      expect(node.label, copyLabel);
      expect(node.hasAction(SemanticsAction.tap), isTrue);
      expect(node.flagsCollection.isButton, isTrue);

      final size = tester.getSize(find.byType(BullButton));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('copying writes the exact stored string, spaces and all', (
    tester,
  ) async {
    mockClipboard(tester);

    for (final passphrase in [
      dotThenSpace,
      spaceThenDot,
      allSpaces,
      escapes,
      withSpace,
    ]) {
      final seed = await rescuedMnemonic(tester, passphrase: passphrase);
      await tester.pumpWidget(shown(seed));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BullButton));
      await tester.pump();

      expect(
        clipboardWrites.last,
        passphrase,
        reason: 'the stored string must reach the clipboard unchanged',
      );
      await settleToast(tester);
    }

    expect(clipboardWrites, [
      dotThenSpace,
      spaceThenDot,
      allSpaces,
      escapes,
      withSpace,
    ], reason: 'five presses, five verbatim writes');
  });

  testWidgets('the confirmation is generic and keeps the value sealed', (
    tester,
  ) async {
    mockClipboard(tester);
    final semantics = tester.ensureSemantics();
    try {
      final seed = await rescuedMnemonic(tester, passphrase: withSpace);
      await tester.pumpWidget(shown(seed));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BullButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(copiedMessage), findsOneWidget);
      expect(find.textContaining(withSpace, findRichText: true), findsNothing);
      expect(find.byType(PaintedPassphrase), findsNothing);

      final announced = semanticsStrings(tester).join('\n');
      expect(announced, contains(copyLabel));
      expect(announced, contains(copiedMessage));
      for (final part in [withSpace, withSpace.replaceAll(' ', '\u00b7')]) {
        expect(announced, isNot(contains(part)), reason: 'sealed: $part');
      }

      final button = tester
          .getSemantics(find.bySemanticsLabel(copyLabel))
          .getSemanticsData();
      expect(button.value, isEmpty);
      expect(button.hint, isEmpty);
      expect(button.tooltip, isNot(contains(withSpace)));

      await settleToast(tester);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a hidden, absent or empty passphrase offers no action', (
    tester,
  ) async {
    final hidden = await rescuedMnemonic(tester, passphrase: withSpace);
    await tester.pumpWidget(
      host(
        LegacySeedView(
          seed: hidden,
          passphraseLabel: 'Passphrase',
          passphraseCopyLabel: copyLabel,
          passphraseCopiedMessage: copiedMessage,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BullButton), findsNothing);
    expect(find.textContaining(withSpace, findRichText: true), findsNothing);

    final empty = await rescuedMnemonic(tester, passphrase: '');
    await tester.pumpWidget(shown(empty));
    await tester.pumpAndSettle();
    expect(find.byType(BullButton), findsNothing);

    final absent = await rescuedWithoutPassphrase(tester);
    await tester.pumpWidget(shown(absent));
    await tester.pumpAndSettle();
    expect(find.byType(BullButton), findsNothing);
    expect(find.text('Passphrase'), findsNothing);
  });

  testWidgets('equal-length passphrases announce the same tree', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      Future<List<String>> announce(String passphrase) async {
        final seed = await rescuedMnemonic(tester, passphrase: passphrase);
        await tester.pumpWidget(shown(seed));
        await tester.pumpAndSettle();
        return semanticsStrings(tester);
      }

      expect(withSpace.length, noSpace.length);
      final spaceTree = await announce(withSpace);
      final noSpaceTree = await announce(noSpace);
      expect(spaceTree, noSpaceTree);

      final dotTree = await announce(dotThenSpace);
      final spaceDotTree = await announce(spaceThenDot);
      expect(dotTree, spaceDotTree);
      expect(dotTree, spaceTree);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a shown passphrase needs the host copy to be supplied', (
    tester,
  ) async {
    final seed = await rescuedMnemonic(tester, passphrase: withSpace);

    expect(
      () => LegacySeedView(seed: seed, showPassphrase: true),
      throwsAssertionError,
    );
    expect(
      () => LegacySeedView(
        seed: seed,
        showPassphrase: true,
        passphraseCopyLabel: copyLabel,
      ),
      throwsAssertionError,
    );
    expect(
      () => LegacySeedView(
        seed: seed,
        showPassphrase: true,
        passphraseCopyLabel: copyLabel,
        passphraseCopiedMessage: copiedMessage,
      ),
      throwsAssertionError,
    );
  });

  testWidgets('a copy that lands after unmount shows no confirmation', (
    tester,
  ) async {
    final gate = Completer<void>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        await gate.future;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final seed = await rescuedMnemonic(tester, passphrase: withSpace);
    await tester.pumpWidget(shown(seed));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BullButton));
    await tester.pump();

    // The view is gone before the platform answers.
    await tester.pumpWidget(host(const SizedBox.shrink()));
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.text(copiedMessage), findsNothing);
  });

  testWidgets('a copy action built before the lock writes nothing after it', (
    tester,
  ) async {
    mockClipboard(tester);
    final (seed, rescue) = await rescuedMnemonicWithRescue(
      tester,
      passphrase: withSpace,
    );
    await tester.pumpWidget(shown(seed));
    await tester.pumpAndSettle();

    // The action the user's tap will reach, captured while the handle is
    // still current.
    final onPressed = tester
        .widget<BullButton>(find.byType(BullButton))
        .onPressed;

    // The lock lands after the action was built and before it is delivered:
    // no rebuild happens in between, so the widget still shows its button.
    await tester.runAsync(rescue.close);
    expect(find.byType(BullButton), findsOneWidget);

    onPressed();
    await tester.pump();

    // The material is resolved again at delivery, so an expired handle
    // neither writes nor confirms.
    expect(
      clipboardWrites,
      isEmpty,
      reason: 'an expired handle copies nothing',
    );
    expect(find.text(copiedMessage), findsNothing);

    // A stale view still rebuilds into nothing, as before.
    await tester.pumpWidget(shown(seed));
    expect(find.byType(BullButton), findsNothing);
  });

  testWidgets('a copy action outliving the permission writes nothing', (
    tester,
  ) async {
    mockClipboard(tester);
    var permitted = true;
    final seed = await rescuedMnemonic(tester, passphrase: withSpace);
    await tester.pumpWidget(shownWhile(seed, () => permitted));
    await tester.pumpAndSettle();

    // The action the user's tap will reach, captured while the permission is
    // still granted and no rebuild will ever refresh it.
    final onPressed = tester
        .widget<BullButton>(find.byType(BullButton))
        .onPressed;

    // The host loses screen-capture protection after this action was built:
    // the handle is still current, so only the permission can stop the write.
    permitted = false;
    onPressed();
    await tester.pump();

    expect(
      clipboardWrites,
      isEmpty,
      reason: 'a revoked permission copies nothing',
    );
    expect(find.text(copiedMessage), findsNothing);

    // The same live action copies once the permission is confirmed again.
    permitted = true;
    onPressed();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(clipboardWrites, [withSpace]);
    expect(find.text(copiedMessage), findsOneWidget);
    await settleToast(tester);
  });

  testWidgets('the words are painted and stay out of semantics', (
    tester,
  ) async {
    final seed = await rescuedMnemonic(tester, passphrase: withSpace);

    await tester.pumpWidget(shown(seed));

    expect(find.byType(PaintedMnemonic), findsOneWidget);
    // The words sit inside the seal, and nothing readable carries the value.
    expect(
      find.descendant(
        of: find
            .ancestor(
              of: find.byType(PaintedMnemonic),
              matching: find.byType(ExcludeSemantics),
            )
            .first,
        matching: find.textContaining(withSpace, findRichText: true),
      ),
      findsNothing,
    );
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('abandon')), findsNothing);
    expect(find.bySemanticsLabel(RegExp(withSpace)), findsNothing);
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
    if (seed == null) fail('the rescue returned no seed');

    await tester.pumpWidget(
      host(LegacySeedView(seed: seed, bytesLabel: 'Raw seed (hex)')),
    );

    // The value is the wallet's recovery path, so it is painted and not
    // replaced by a "contact support" placeholder.
    expect(find.byType(PaintedSeedHex), findsOneWidget);
    expect(find.byType(PaintedMnemonic), findsNothing);
    expect(find.byType(BullButton), findsNothing);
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
