import 'dart:async';

import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullMnemonicWordsShimmer,
        BullSizes,
        BullSpacing,
        BullText,
        BullThemeX,
        BullTypographyX;
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:physical_backup_verification/physical_backup_verification.dart';
import 'package:physical_backup_verification/src/physical_backup_challenge.dart'
    show PhysicalBackupChallengeTile;
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';

final _labels = (
  privacyUnavailable: 'Protection unavailable',
  retry: 'Retry',
  instruction: 'Order the tiles',
  wordNumber: (int number) => 'Word $number',
  allWordsSelected: 'All selected',
  incorrectOrder: 'Incorrect order',
  unavailable: 'Backup unavailable',
  passphrasePrompt: 'Enter the passphrase',
  passphraseLabel: 'Passphrase',
  showPassphrase: 'Show passphrase',
  hidePassphrase: 'Hide passphrase',
  whitespaceWarning: 'Leading or trailing space',
  incorrectPassphrase: 'Incorrect passphrase',
  continueLabel: 'Continue',
);

class _Storage extends FakeSecureStoragePlatform {
  Completer<void>? delay;
  bool readStarted = false;
  bool delayedReadFinished = false;

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    if (delay case final pending?) {
      readStarted = true;
      await pending.future;
      final result = await super.read(key: key, options: options);
      delayedReadFinished = true;
      return result;
    }
    return super.read(key: key, options: options);
  }
}

void main() {
  const channel = MethodChannel('com.flutterplaza.no_screenshot_methods');
  late _Storage store;
  late Secret protected;
  late Secret replacement;

  setUp(() async {
    store = _Storage()..install();
    final secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => '/tmp',
    );
    // The published zero-entropy BIP39 fixture, never production material.
    final words = [...List.filled(11, 'abandon'), 'about'];
    Future<Secret> import(String passphrase) async => (await secrets.import(
      words: words,
      passphrase: passphrase,
      language: Language.english,
    ) as Ok<Secret, SecretFailure>).value;
    protected = await import('fixture passphrase');
    replacement = await import('');
  });

  Future<void> render(
    WidgetTester tester,
    Secret secret,
    List<PhysicalBackupProof> proofs,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        PhysicalBackupChallenge(
          secret: secret,
          labels: _labels,
          onVerified: proofs.add,
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('does not mount the sealed challenge if protection is refused', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final proofs = <PhysicalBackupProof>[];
    await render(tester, replacement, proofs);
    expect(find.byType(MnemonicChallenge), findsNothing);
    expect(find.text('Protection unavailable'), findsOneWidget);
    expect(proofs, isEmpty);
  });

  testWidgets('only the sealed verdict emits one fingerprint-bound proof', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final proofs = <PhysicalBackupProof>[];
    await render(tester, replacement, proofs);
    final challenge = tester.widget<MnemonicChallenge>(
      find.byType(MnemonicChallenge),
    );
    challenge.onProgress?.call(12, 12);
    expect(proofs, isEmpty);
    challenge.onSolved();
    challenge.onSolved();
    expect(proofs.single.fingerprint, replacement.id);
  });

  for (final replaceSecret in [false, true]) {
    testWidgets('drops a pending passphrase verdict after '
        '${replaceSecret ? 'secret replacement' : 'backgrounding'}', (
      tester,
    ) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final proofs = <PhysicalBackupProof>[];
      await render(tester, protected, proofs);
      final sealed = tester.widget<MnemonicChallenge>(
        find.byType(MnemonicChallenge),
      );
      // Signal only the sealed widget's verdict. This tests session
      // invalidation, not BIP39 or the tile order comparison in Secrets.
      sealed.onSolved();
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'fixture passphrase');
      final pending = Completer<void>();
      store.delay = pending;
      await tester.tap(find.text('CONTINUE'));
      await tester.pump();
      expect(store.readStarted, isTrue);

      if (replaceSecret) {
        await render(tester, replacement, proofs);
      } else {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
      store.delay = null;
      pending.complete();
      await tester.pump();
      expect(store.delayedReadFinished, isTrue);
      expect(proofs, isEmpty);
    });
  }

  Future<void> pumpUntilTiles(WidgetTester tester) async {
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      if (find.byType(PhysicalBackupChallengeTile).evaluate().isNotEmpty) {
        return;
      }
    }
  }

  String? tileWordText(Element tileElement) {
    String? found;
    void visit(Element element) {
      if (found != null) return;
      final text = paintedTextOf(element);
      if (text != null) {
        found = text;
        return;
      }
      element.visitChildElements(visit);
    }

    tileElement.visitChildElements(visit);
    return found;
  }

  testWidgets(
    'uses Field Manual instructions typography and aligned shimmer while loading',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final pending = Completer<void>();
      store.delay = pending;
      final proofs = <PhysicalBackupProof>[];
      await render(tester, replacement, proofs);

      final headingFinder = find.byWidgetPredicate(
        (widget) => widget is BullText && widget.text == 'Order the tiles',
      );
      final promptFinder = find.byWidgetPredicate(
        (widget) => widget is BullText && widget.text == 'Word 1',
      );
      expect(headingFinder, findsOneWidget);
      expect(promptFinder, findsOneWidget);

      final headingContext = tester.element(headingFinder);
      final heading = tester.widget<BullText>(headingFinder);
      final prompt = tester.widget<BullText>(promptFinder);
      expect(
        heading.style,
        headingContext.bullType.subtitle.copyWith(
          fontWeight: FontWeight.w600,
          color: headingContext.bull.text,
        ),
      );
      expect(
        prompt.style,
        headingContext.bullType.caption.copyWith(
          fontWeight: FontWeight.w700,
          color: headingContext.bull.textMuted,
          letterSpacing: 0,
        ),
      );

      final shimmer = tester.widget<BullMnemonicWordsShimmer>(
        find.byType(BullMnemonicWordsShimmer),
      );
      expect(shimmer.itemHeight, 40);
      expect(shimmer.bottomSpacing, 8);

      store.delay = null;
      pending.complete();
      await pumpUntilTiles(tester);
    },
  );

  testWidgets(
    'renders unboxed hairline rows and updates placed tile styling on tap',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final proofs = <PhysicalBackupProof>[];
      await render(tester, replacement, proofs);
      await pumpUntilTiles(tester);

      final tilesFinder = find.byType(PhysicalBackupChallengeTile);
      expect(tilesFinder, findsNWidgets(12));
      expect(find.text('00'), findsNothing);
      expect(find.text('—'), findsNWidgets(12));

      final tileContext = tester.element(tilesFinder.first);
      final colors = tileContext.bull;
      for (final ink in tester.widgetList<Ink>(
        find.descendant(of: tilesFinder, matching: find.byType(Ink)),
      )) {
        final decoration = ink.decoration;
        expect(decoration, isA<BoxDecoration>());
        final border = (decoration as BoxDecoration).border;
        expect(
          border,
          Border(
            bottom: BorderSide(
              color: colors.outlineVariant,
              width: BullSizes.borderHairline,
            ),
          ),
        );
      }

      Element? firstMatchingTile;
      for (final element in tilesFinder.evaluate()) {
        if (tileWordText(element) == 'abandon') {
          firstMatchingTile = element;
          break;
        }
      }
      expect(firstMatchingTile, isNotNull);
      await tester.tap(find.byElementPredicate((e) => e == firstMatchingTile));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Word 2'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(11));

      final placedLabel = tester.widget<BullText>(
        find.byWidgetPredicate(
          (widget) => widget is BullText && widget.text == '1',
        ),
      );
      expect(
        placedLabel.style,
        tileContext.bullType.compactHeading.copyWith(color: colors.primaryText),
      );

      final placedTile = find.byWidgetPredicate(
        (widget) => widget is PhysicalBackupChallengeTile && widget.isPlaced,
      );
      expect(placedTile, findsOneWidget);
      expect(
        tester.widget<PhysicalBackupChallengeTile>(placedTile).onTap,
        isNull,
      );
      final placedInk = tester.widget<Ink>(
        find.descendant(of: placedTile, matching: find.byType(Ink)),
      );
      final placedDecoration = placedInk.decoration as BoxDecoration;
      expect(
        placedDecoration.border,
        Border(bottom: BorderSide(color: colors.primaryText, width: 2)),
      );
    },
  );

  testWidgets(
    'PhysicalBackupChallengeTile exposes semantics and meets tap target guidelines',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        var tapped = false;
        await tester.pumpWidget(
          wrapWithTheme(
            Row(
              children: [
                Expanded(
                  child: PhysicalBackupChallengeTile(
                    key: const ValueKey('unplaced'),
                    word: const Text('abandon'),
                    isPlaced: false,
                    position: null,
                    onTap: () => tapped = true,
                  ),
                ),
                const Expanded(
                  child: PhysicalBackupChallengeTile(
                    key: ValueKey('placed'),
                    word: Text('about'),
                    isPlaced: true,
                    position: 1,
                    onTap: null,
                  ),
                ),
              ],
            ),
          ),
        );

        final unplacedFinder = find.byKey(const ValueKey('unplaced'));
        final placedFinder = find.byKey(const ValueKey('placed'));
        expect(
          tester.getSize(unplacedFinder).height,
          greaterThanOrEqualTo(BullSizes.touchTarget),
        );
        expect(
          tester.getSize(placedFinder).height,
          greaterThanOrEqualTo(BullSizes.touchTarget),
        );

        final unplacedSemantics = tester.getSemantics(unplacedFinder);
        expect(
          unplacedSemantics,
          isSemantics(
            isButton: true,
            hasSelectedState: true,
            isSelected: false,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
          ),
        );
        expect(unplacedSemantics.label, contains('—'));

        final placedSemantics = tester.getSemantics(placedFinder);
        expect(
          placedSemantics,
          isSemantics(
            isButton: true,
            hasSelectedState: true,
            isSelected: true,
            hasEnabledState: true,
            isEnabled: false,
            hasTapAction: false,
          ),
        );
        expect(placedSemantics.label, contains('1'));

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        await tester.tap(unplacedFinder);
        await tester.pump();
        expect(tapped, isTrue);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'PhysicalBackupChallengeTile handles 24 words, long word, and textScaler 2.0 without overflow',
    (tester) async {
      const words = [
        'alpha01',
        'bravo02',
        'charlie03',
        'delta04',
        'echo05',
        'foxtrot06',
        'golf07',
        'hotel08',
        'india09',
        'juliet10',
        'kilo11',
        'lima12',
        'mike13',
        'november14',
        'oscar15',
        'papa16',
        'quebec17',
        'romeo18',
        'sierra19',
        'tango20',
        'uniform21',
        'victor22',
        'whiskey23',
        'counterrevolutionary',
      ];

      tester.view.physicalSize = const Size(402 * 2, 874 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        wrapWithTheme(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(402, 874),
              textScaler: TextScaler.linear(2.0),
            ),
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              itemCount: 12,
              itemBuilder: (context, row) => Row(
                children: [
                  Expanded(
                    child: PhysicalBackupChallengeTile(
                      word: BullText(words[row], style: context.bullType.body),
                      isPlaced: row.isEven,
                      position: row.isEven ? row + 1 : null,
                      onTap: row.isEven ? null : () {},
                    ),
                  ),
                  Expanded(
                    child: PhysicalBackupChallengeTile(
                      word: BullText(
                        words[row + 12],
                        style: context.bullType.body,
                      ),
                      isPlaced: true,
                      position: row + 13,
                      onTap: null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('counterrevolutionary'),
        200,
        scrollable: find.byType(Scrollable),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('24'), findsOneWidget);
      expect(find.text('counterrevolutionary'), findsOneWidget);

      final indexBoxes = tester.widgetList<SizedBox>(
        find.descendant(
          of: find.byType(PhysicalBackupChallengeTile),
          matching: find.byWidgetPredicate(
            (widget) => widget is SizedBox && widget.width == 28,
          ),
        ),
      );
      expect(indexBoxes, isNotEmpty);
    },
  );

  testWidgets('pins the passphrase continue action at the bottom of the '
      'viewport when content overflows', (tester) async {
    tester.view.physicalSize = const Size(360, 320);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await render(tester, protected, <PhysicalBackupProof>[]);
    final sealed = tester.widget<MnemonicChallenge>(
      find.byType(MnemonicChallenge),
    );
    sealed.onSolved();
    await tester.pump();

    final continueButton = find.ancestor(
      of: find.text('CONTINUE'),
      matching: find.byType(BullButton),
    );
    expect(continueButton, findsOneWidget);
    expect(
      find.ancestor(
        of: continueButton,
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );
    final buttonRect = tester.getRect(continueButton);
    expect(buttonRect.bottom, 320 - BullSpacing.md);
    expect(buttonRect.left, BullSpacing.page);
    expect(buttonRect.right, 360 - BullSpacing.page);
  });
}
