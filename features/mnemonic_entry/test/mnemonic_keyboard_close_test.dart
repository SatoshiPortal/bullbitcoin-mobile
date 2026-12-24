import 'dart:ui' show SemanticsAction, Tristate;

import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mnemonic_entry/mnemonic_entry.dart';

final _keyboard = find.byType(BullMnemonicKeyboard);
final _close = find.byIcon(Icons.keyboard_hide);
final _language = find.byKey(const Key('mnemonicLanguageKey'));
Finder _field(int index) => find.byType(TextField).at(index);
TextField _word(WidgetTester tester, int index) =>
    tester.widget<TextField>(_field(index));

Future<void> _mount(WidgetTester tester, String locale, Size viewport) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeData(AppThemeType.dark),
      locale: Locale(locale),
      localizationsDelegates: const [
        MnemonicEntryLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      supportedLocales: MnemonicEntryLocalizations.supportedLocales,
      home: ImportMnemonicPage(
        isLoading: false,
        onBack: () {},
        entry: MnemonicWidget(
          initialLength: bip39.MnemonicLength.words12,
          onSubmit: (_) => fail('Closing the keyboard must not submit.'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, int index) async {
  await tester.tap(_field(index));
  await tester.pumpAndSettle();
  expect(_word(tester, index).focusNode?.hasPrimaryFocus, isTrue);
  expect(_keyboard, findsOneWidget);
}

Future<void> _type(WidgetTester tester, String text) async {
  for (final letter in text.split('')) {
    await tester.tap(
      find.descendant(of: _keyboard, matching: find.text(letter)),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
}

Iterable<SemanticsNode> _nodes(WidgetTester tester) sync* {
  final root = tester
      .getSemantics(find.byType(ImportMnemonicPage))
      .owner
      ?.rootSemanticsNode;
  if (root == null) fail('Expected an active semantics tree.');
  final pending = [root];
  while (pending.isNotEmpty) {
    final node = pending.removeLast();
    yield node;
    node.visitChildren((child) {
      pending.add(child);
      return true;
    });
  }
}

Rect _screenRect(SemanticsNode node) {
  var rect = node.rect;
  for (
    SemanticsNode? ancestor = node;
    ancestor != null;
    ancestor = ancestor.parent
  ) {
    if (ancestor.transform case final transform?) {
      rect = MatrixUtils.transformRect(transform, rect);
    }
  }
  return rect;
}

const _wordBoundary = r'[\p{L}\p{M}\p{N}]';
final _isolatedLetter = RegExp(
  '(?<!$_wordBoundary)\\p{L}\\p{M}*(?!$_wordBoundary)',
  unicode: true,
);

bool _discloses(String copy, Set<String> protectedWords) {
  // These existing labels contain grammatical one-letter words. Extra lines
  // or longer announcements still go through both checks.
  const publicCopy = {'I have a passphrase', 'J’ai une passphrase'};
  return copy
          .split('\n')
          .any(
            (line) =>
                !publicCopy.contains(line.trim()) &&
                _isolatedLetter.hasMatch(line),
          ) ||
      protectedWords.any(
        (value) => RegExp(
          '(?<!$_wordBoundary)${RegExp.escape(value)}(?!$_wordBoundary)',
          caseSensitive: false,
          unicode: true,
        ).hasMatch(copy),
      );
}

void _expectPrivate(WidgetTester tester, Set<String> protectedWords) {
  for (final node in _nodes(tester)) {
    final data = node.getSemanticsData();
    for (final copy in [
      data.label,
      data.value,
      data.increasedValue,
      data.decreasedValue,
      data.hint,
      data.tooltip,
    ]) {
      expect(
        _discloses(copy, protectedWords),
        isFalse,
        reason: 'A semantics node discloses input, a suggestion or a letter.',
      );
    }
  }
}

void main() {
  test('privacy detector sees disclosures embedded in announcements', () {
    for (final copy in [
      'Letter X is available',
      'Key e\u0301 pressed',
      'Current text: ACT, caret at 3',
      'Suggestion: action.',
      'I have a passphrase\nb',
    ]) {
      expect(_discloses(copy, {'act', 'action'}), isTrue);
    }
    for (final copy in [
      'I have a passphrase',
      'Recovery phrase language: EN',
      'Actions',
    ]) {
      expect(_discloses(copy, {'act', 'action'}), isFalse);
    }
  });

  testWidgets('the idle form has no unnamed background dismissal', (
    tester,
  ) async {
    await _mount(tester, 'en', const Size(390, 844));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  for (final (locale, label, languageName) in [
    ('en', 'Close keyboard', 'Recovery phrase language'),
    ('fr', 'Fermer le clavier', 'Langue de la phrase de récupération'),
    ('de', 'Tastatur schließen', 'Sprache der Wiederherstellungsphrase'),
  ]) {
    for (final viewport in [const Size(390, 844), const Size(320, 568)]) {
      testWidgets(
        '$locale at ${viewport.width.toInt()} dp: named, aligned targets',
        (tester) async {
          await _mount(tester, locale, viewport);
          await _open(tester, 0);
          await _type(tester, 'act');
          expect(_word(tester, 0).controller?.text, 'act');
          final panel = tester.widget<BullMnemonicKeyboard>(_keyboard);
          expect(panel.suggestions, isNotEmpty);
          _expectPrivate(tester, {'act', ...panel.suggestions});

          final close = find.bySemanticsLabel(label);
          expect(close, findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (widget) => widget is Tooltip && widget.message == label,
            ),
            findsOneWidget,
          );
          expect(
            tester.getSemantics(close),
            matchesSemantics(
              label: label,
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              isFocusable: true,
              hasFocusAction: true,
              hasTapAction: true,
            ),
          );
          for (final (finder, name) in [
            (close, label),
            (_language, '$languageName: EN'),
          ]) {
            final node = tester.getSemantics(finder);
            final data = node.getSemanticsData();
            expect([data.label, data.tooltip], contains(name));
            expect(data.hasAction(SemanticsAction.tap), isTrue);
            final rect = _screenRect(node);
            expect(rect.width, greaterThanOrEqualTo(48));
            expect(rect.height, greaterThanOrEqualTo(48));
          }

          final caps = find.descendant(
            of: _keyboard,
            matching: find.byType(InkWell),
          );
          Rect cap(Finder child) =>
              tester.getRect(find.ancestor(of: child, matching: caps));
          final hide = cap(_close);
          final language = tester.getRect(_language);
          final delete = cap(find.byIcon(Icons.backspace_outlined));
          final next = tester.getRect(
            find.byKey(const Key('mnemonicEnterKey')),
          );
          final shuffle = tester.getRect(
            find.byKey(const Key('mnemonicParanoidToggle')),
          );
          expect(language.left, hide.left);
          expect(language.right, hide.right);
          expect(delete.left, next.left);
          expect(delete.right, next.right);
          expect(language.top, delete.top);
          expect(hide.top, next.top);
          expect(hide.top, shuffle.top);
          expect(shuffle.center.dx, closeTo(viewport.width / 2, 0.001));
          expect(
            hide.top - language.bottom,
            closeTo(BullMnemonicKeyboard.rowGap, 0.001),
          );
          var right = language.right;
          for (final letter in 'zxcvbnm'.split('')) {
            final rect = cap(
              find.descendant(of: _keyboard, matching: find.text(letter)),
            );
            expect(rect.top, language.top);
            expect(rect.bottom, language.bottom);
            expect(
              rect.left - right,
              closeTo(BullMnemonicKeyboard.keyGap, 0.001),
            );
            right = rect.right;
          }
          expect(
            delete.left - right,
            closeTo(BullMnemonicKeyboard.keyGap, 0.001),
          );
          expect(tester.takeException(), isNull);

          // Evaluate the full tree. Only the known auxiliary keys and length
          // selector may fail; their failures must not hide any new failures.
          final labels =
              (await labeledTapTargetGuideline.evaluate(tester)).reason ?? '';
          final unnamed = RegExp(r'SemanticsNode#(\d+)\(')
              .allMatches(labels)
              .map((match) => match.group(1))
              .toSet();
          final unnamedRects = _nodes(tester)
              .where((node) => unnamed.contains('${node.id}'))
              .map(_screenRect)
              .toList();
          expect(unnamedRects, hasLength(2));
          for (final rect in [delete, next]) {
            expect(
              unnamedRects.where((item) => item.contains(rect.center)),
              hasLength(1),
            );
          }
          final sizes =
              (await androidTapTargetGuideline.evaluate(tester)).reason ?? '';
          expect(
            RegExp('expected tap target size').allMatches(sizes),
            hasLength(5),
          );
          for (final length in [12, 15, 18, 21, 24]) {
            expect(sizes, contains('label: "$length"'));
          }
        },
      );
    }
  }

  testWidgets(
    'tap, Enter, and Escape dismiss without changing the active word',
    (tester) async {
      await _mount(tester, 'fr', const Size(390, 844));
      await _open(tester, 1);
      // An unfinished prefix cannot be advanced with the keyboard's return key.
      await _type(tester, 'ac');
      final protectedWords = {
        'ac',
        ...tester.widget<BullMnemonicKeyboard>(_keyboard).suggestions,
      };
      expect(protectedWords.length, greaterThan(1));
      final action = find.bySemanticsLabel('Fermer le clavier');
      expect(action, findsOneWidget);
      await tester.tapAt(const Offset(3, 445));
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);
      final labels = MnemonicEntryLocalizations.of(
        tester.element(find.byType(MnemonicWidget)),
      );

      void expectClosed() {
        expect(_keyboard, findsNothing);
        expect(_word(tester, 1).focusNode?.hasPrimaryFocus, isTrue);
        expect(_word(tester, 1).controller?.text, 'ac');
        expect(_word(tester, 0).controller?.text, isEmpty);
        expect(_word(tester, 2).controller?.text, isEmpty);
        expect(find.text(labels.emptyMnemonicWordsError), findsNothing);
        _expectPrivate(tester, protectedWords);
      }

      await _key(tester, LogicalKeyboardKey.tab);
      expect(_word(tester, 1).focusNode?.hasPrimaryFocus, isFalse);
      expect(
        tester
            .getSemantics(action)
            .getSemanticsData()
            .flagsCollection
            .isFocused,
        Tristate.isTrue,
      );
      _expectPrivate(tester, protectedWords);
      await _key(tester, LogicalKeyboardKey.tab, shift: true);
      expect(_keyboard, findsOneWidget);
      expect(_word(tester, 1).focusNode?.hasPrimaryFocus, isTrue);
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.enter);
      expectClosed();
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await _key(tester, LogicalKeyboardKey.enter);
      expect(action, findsOneWidget);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expectClosed();

      await _open(tester, 1);
      await _key(tester, LogicalKeyboardKey.tab);
      await _key(tester, LogicalKeyboardKey.escape);
      expectClosed();

      await _open(tester, 1);
      await _key(tester, LogicalKeyboardKey.escape);
      expectClosed();

      await _open(tester, 1);
      final node = tester.getSemantics(action);
      final owner = node.owner;
      if (owner == null) fail('Expected a mounted accessibility action.');
      owner.performAction(node.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expectClosed();
    },
  );

  testWidgets('the relocated language key still opens its named menu', (
    tester,
  ) async {
    await _mount(tester, 'fr', const Size(320, 568));
    await _open(tester, 0);
    await tester.tap(_language);
    await tester.pumpAndSettle();
    final backdrop = find.bySemanticsLabel('Fermer le menu du clavier');
    expect(backdrop, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mnemonicLanguageOption2')));
    await tester.pumpAndSettle();
    expect(backdrop, findsNothing);
    expect(tester.widget<BullMnemonicKeyboard>(_keyboard).selectedLanguage, 2);
    expect(
      find.descendant(of: _keyboard, matching: find.text('FR')),
      findsOneWidget,
    );
    expect(_word(tester, 0).focusNode?.hasPrimaryFocus, isTrue);
  });
}
