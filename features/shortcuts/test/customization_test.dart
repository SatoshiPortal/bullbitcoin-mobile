import 'dart:async';
import 'dart:convert';

import 'package:shortcuts/shortcuts.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullBottomSheet,
        BullButton,
        BullSheetContent,
        BullShortcut,
        BullShapes,
        BullSnackBar,
        BullTopBar,
        BullTypography;
import 'package:bull_ui/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'shortcuts_test.dart' show MemoryStorage;

Future<void> openEditor(
  WidgetTester tester,
  ShortcutsCubit facade, {
  Locale locale = const Locale('en'),
  double textScale = 1,
  bool dark = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('fr')],
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        extensions: [
          dark
              ? testBullTheme.copyWith(
                  background: const Color(0xFF000000),
                  surface: const Color(0xFF171717),
                  surfaceContainerHighest: const Color(0xFF303030),
                  text: const Color(0xFFFFFFFF),
                )
              : testBullTheme,
          BullShapes.standard,
          BullTypography.standard,
        ],
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
      localizationsDelegates: const [
        ShortcutsFallbackDelegate(),
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                ShortcutsCustomizationSheet.show(context, cubit: facade),
            child: const Text('Open editor'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open editor'));
  await tester.pumpAndSettle();
}

ShortcutsLocalizations localizations(WidgetTester tester) =>
    ShortcutsLocalizations.of(
      tester.element(find.byType(ShortcutsCustomizationView)),
    );

Future<void> clearNotice(WidgetTester tester) async {
  BullSnackBar.dismiss();
  await tester.pumpAndSettle();
}

String? homeValue(String? raw) {
  if (raw == null) return null;
  final value = jsonDecode(raw);
  return jsonEncode((value as Map)['home']);
}

Future<void> semanticMove(
  WidgetTester tester,
  Shortcut action,
  String label,
) async {
  final handle = tester.ensureSemantics();
  try {
    final row = find.byKey(ValueKey(action.id));
    if (row.evaluate().isEmpty) {
      await tester.scrollUntilVisible(row, 100);
      await tester.pumpAndSettle();
    }
    final viewport = tester.getRect(
      find.ancestor(
        of: find.byKey(const ValueKey('shortcuts-list')),
        matching: find.byType(Scrollable),
      ),
    );
    final bounds = tester.getRect(row);
    if (bounds.top < viewport.top || bounds.bottom > viewport.bottom) {
      await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
      await tester.pumpAndSettle();
    }
    final node = tester.getSemantics(
      find
          .descendant(
            of: row,
            matching: find.byType(Semantics),
            matchRoot: true,
          )
          .first,
    );
    final ids = node.getSemanticsData().customSemanticsActionIds ?? [];
    expect(
      ids.map((id) => CustomSemanticsAction.getAction(id)?.label),
      contains(label),
      reason: 'Accessible action for ${action.id}, node ${node.label}',
    );
    final id = ids.singleWhere(
      (id) => CustomSemanticsAction.getAction(id)?.label == label,
    );
    final owner = node.owner;
    expect(owner, isNotNull);
    owner?.performAction(node.id, SemanticsAction.customAction, id);
    await tester.pumpAndSettle();
  } finally {
    handle.dispose();
  }
}

void main() {
  stressEditorTests();
  testWidgets('long press on a Home tile reorders and saves at drop', (
    tester,
  ) async {
    final storage = _EditorStorage();
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final from = tester.getRect(find.byKey(const ValueKey('transfer')));
    final to = tester.getRect(find.byKey(const ValueKey('history')));
    final gesture = await tester.startGesture(from.center);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const ValueKey('shortcut-drag-feedback')),
      findsOneWidget,
    );
    expect(storage.writes, 0);
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(milliseconds: 30));
    await gesture.moveTo(to.center);
    await tester.pump(const Duration(milliseconds: 350));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(homeValue(storage.value), '["transfer","history","exchange"]');
    expect(storage.writes, 1);
    expect(find.byType(ShortcutsCustomizationView), findsOneWidget);
  });

  for (final locale in ['en', 'fr']) {
    testWidgets('two sections and an outlined secondary reset in $locale', (
      tester,
    ) async {
      final storage = MemoryStorage();
      await openEditor(
        tester,
        createShortcutsCubit(
          storage: storage,
          warning: (_) {},
          exchangeVisible: Stream.value(true),
          exchangeEntry: Stream.value(true),
        ),
        locale: Locale(locale),
      );
      final l10n = localizations(tester);
      expect(find.text(l10n.onHome), findsOneWidget);
      expect(find.text(l10n.dragHint), findsOneWidget);
      expect(find.text(l10n.reset.toUpperCase()), findsOneWidget);
      expect(find.text('Save changes'), findsNothing);
      expect(find.text('These favorites appear in More'), findsNothing);
      expect(storage.value, isNull);
      final reset = tester.widget<BullButton>(find.byType(BullButton));
      expect(reset.label, l10n.reset);
      expect(reset.outlined, isTrue);
      final resetDecoration =
          tester
                  .widget<Container>(
                    find
                        .descendant(
                          of: find.byType(BullButton),
                          matching: find.byType(Container),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      expect(resetDecoration.color, testBullTheme.transparent);
      expect(
        resetDecoration.border,
        Border.all(color: testBullTheme.text, width: 1.5),
      );
      expect(
        tester.getRect(find.text(l10n.reset.toUpperCase())).bottom,
        lessThanOrEqualTo(
          tester.view.physicalSize.height / tester.view.devicePixelRatio,
        ),
      );
      expect(
        find.byType(BullShortcut),
        findsNWidgets(Shortcut.values.length + 1),
      );
      await tester.scrollUntilVisible(find.text(l10n.inMore), 120);
      expect(find.text(l10n.inMore), findsOneWidget);
    });
  }

  testWidgets('moving a fourth action Home displaces the old third into More', (
    tester,
  ) async {
    final storage = _EditorStorage();
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final l10n = localizations(tester);
    await semanticMove(tester, Shortcut.pay, l10n.moveToHome);
    expect(homeValue(storage.value), '["history","transfer","pay"]');
    final value = jsonDecode(storage.value ?? '{}') as Map;
    expect((value['more'] as List).first, 'exchange');
    expect(storage.writes, 1);
  });

  testWidgets('moving between sections saves each operation immediately', (
    tester,
  ) async {
    final storage = _EditorStorage()
      ..value = '{"home":["map","transfer"],"more":[]}';
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final l10n = localizations(tester);
    await semanticMove(tester, Shortcut.pay, l10n.moveToHome);
    expect(homeValue(storage.value), '["map","transfer","pay"]');
    await semanticMove(tester, Shortcut.pay, l10n.moveToMore);
    expect(homeValue(storage.value), '["map","transfer"]');
    expect(storage.writes, 2);
  });

  testWidgets('failed write rolls back and shows saveFailed in a SnackBar', (
    tester,
  ) async {
    final storage = _EditorStorage()
      ..value = '{"home":["map","transfer"],"more":[]}'
      ..failWrite = true;
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final l10n = localizations(tester);
    try {
      await semanticMove(tester, Shortcut.map, l10n.moveToMore);
      await tester.pumpAndSettle();
      expect(homeValue(storage.value), '["map","transfer"]');
      expect(find.text(l10n.map), findsOneWidget);
      expect(find.text(l10n.saveFailed), findsOneWidget);
      storage.failWrite = false;
      await semanticMove(tester, Shortcut.map, l10n.moveToMore);
      await tester.pumpAndSettle();
      expect(homeValue(storage.value), '["transfer"]');
    } finally {
      await clearNotice(tester);
    }
  });

  testWidgets(
    'Restore defaults persists immediately and Undo restores the complete previous list',
    (tester) async {
      final original = '{"home":["pay","map","transfer","exchange"],"more":[]}';
      final storage = _EditorStorage()..value = original;
      final facade = createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(false),
      );
      await openEditor(tester, facade);
      final l10n = localizations(tester);
      try {
        await tester.tap(find.text(l10n.reset.toUpperCase()));
        await tester.pumpAndSettle();
        expect(storage.value, isNull);
        expect(facade.state.selection, isNull);
        expect(find.byType(ShortcutsCustomizationView), findsOneWidget);
        expect(find.text(l10n.defaultsRestored), findsOneWidget);
        await tester.tap(find.text(l10n.undo));
        await tester.pumpAndSettle();
        expect(storage.value, original);
        expect(facade.state.selection?.actions.first, Shortcut.pay);
      } finally {
        await clearNotice(tester);
      }
    },
  );

  for (final previous in <String?>[null, '{"home":[],"more":[]}']) {
    testWidgets(
      'Undo preserves automatic versus explicitly empty preference $previous',
      (tester) async {
        final storage = _EditorStorage()..value = previous;
        await openEditor(
          tester,
          createShortcutsCubit(
            storage: storage,
            warning: (_) {},
            exchangeVisible: Stream.value(true),
            exchangeEntry: Stream.value(true),
          ),
        );
        final l10n = localizations(tester);
        try {
          await tester.tap(find.text(l10n.reset.toUpperCase()));
          await tester.pumpAndSettle();
          expect(storage.value, isNull);
          await tester.tap(find.text(l10n.undo));
          await tester.pumpAndSettle();
          expect(storage.value, previous);
        } finally {
          await clearNotice(tester);
        }
      },
    );
  }

  testWidgets('failed reset keeps the old selection and offers no Undo', (
    tester,
  ) async {
    final storage = _EditorStorage()
      ..value = '{"home":["pay"],"more":[]}'
      ..failRemove = true;
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final l10n = localizations(tester);
    try {
      await tester.tap(find.text(l10n.reset.toUpperCase()));
      await tester.pumpAndSettle();
      expect(homeValue(storage.value), '["pay"]');
      expect(find.text(l10n.saveFailed), findsOneWidget);
      expect(find.text(l10n.undo), findsNothing);
    } finally {
      await clearNotice(tester);
    }
  });

  testWidgets('failed Undo stays at defaults and reports the write error', (
    tester,
  ) async {
    final storage = _EditorStorage()..value = '{"home":["pay"],"more":[]}';
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final l10n = localizations(tester);
    try {
      await tester.tap(find.text(l10n.reset.toUpperCase()));
      await tester.pumpAndSettle();
      storage.failWrite = true;
      await tester.tap(find.text(l10n.undo));
      await tester.pumpAndSettle();
      expect(storage.value, isNull);
      expect(find.text(l10n.map), findsOneWidget);
      expect(find.text(l10n.saveFailed), findsOneWidget);
    } finally {
      await clearNotice(tester);
    }
  });

  testWidgets(
    'controls wait for an in-flight write and do not write concurrently',
    (tester) async {
      final gate = Completer<void>();
      final storage = _EditorStorage()
        ..value = '{"home":["map","transfer"],"more":[]}'
        ..gate = gate;
      await openEditor(
        tester,
        createShortcutsCubit(
          storage: storage,
          warning: (_) {},
          exchangeVisible: Stream.value(true),
          exchangeEntry: Stream.value(true),
        ),
      );
      final l10n = localizations(tester);
      await semanticMove(tester, Shortcut.map, l10n.moveToMore);
      await tester.pump();
      expect(storage.writes, 1);
      expect(homeValue(storage.value), '["map","transfer"]');
      expect(
        tester
            .widgetList<LongPressDraggable<Shortcut>>(
              find.byType(LongPressDraggable<Shortcut>),
            )
            .every((tile) => tile.maxSimultaneousDrags == 0),
        isTrue,
      );
      expect(
        tester.widget<BullButton>(find.byType(BullButton)).disabled,
        isTrue,
      );
      gate.complete();
      await tester.pumpAndSettle();
      expect(homeValue(storage.value), '["transfer"]');
      expect(storage.maximumInFlight, 1);
    },
  );

  testWidgets('pending save survives closing the editor', (tester) async {
    final gate = Completer<void>();
    final storage = _EditorStorage()
      ..value = '{"home":["map","transfer"],"more":[]}'
      ..gate = gate;
    final facade = createShortcutsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: Stream.value(true),
      exchangeEntry: Stream.value(true),
    );
    await openEditor(tester, facade);
    final l10n = localizations(tester);
    await semanticMove(tester, Shortcut.map, l10n.moveToMore);
    await tester.pump();
    Navigator.of(tester.element(find.byType(ShortcutsCustomizationView))).pop();
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();
    expect(homeValue(storage.value), '["transfer"]');
    expect(facade.state.selection?.actions, [Shortcut.transfer]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed pending save reports on the root overlay after closing', (
    tester,
  ) async {
    final gate = Completer<void>();
    final storage = _EditorStorage()
      ..value = '{"home":["map","transfer"],"more":[]}'
      ..gate = gate
      ..failWrite = true;
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final l10n = localizations(tester);
    try {
      await semanticMove(tester, Shortcut.map, l10n.moveToMore);
      await tester.pump();
      Navigator.of(tester.element(find.byType(ShortcutsCustomizationView)))
          .pop();
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();
      expect(homeValue(storage.value), '["map","transfer"]');
      expect(find.text(l10n.saveFailed), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await clearNotice(tester);
    }
  });

  testWidgets('Undo remains functional after closing the editor', (
    tester,
  ) async {
    final storage = _EditorStorage()..value = '{"home":["pay"],"more":[]}';
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final l10n = localizations(tester);
    try {
      await tester.tap(find.text(l10n.reset.toUpperCase()));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(ShortcutsCustomizationView)))
          .pop();
      await tester.pumpAndSettle();
      expect(storage.value, isNull);
      await tester.tap(find.text(l10n.undo));
      await tester.pumpAndSettle();
      expect(homeValue(storage.value), '["pay"]');
      expect(tester.takeException(), isNull);
    } finally {
      await clearNotice(tester);
    }
  });

  testWidgets('Undo cannot overwrite a newer confirmed preference', (
    tester,
  ) async {
    final storage = _EditorStorage()..value = '{"home":["pay"],"more":[]}';
    final facade = createShortcutsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: Stream.value(true),
      exchangeEntry: Stream.value(true),
    );
    await openEditor(tester, facade);
    final l10n = localizations(tester);
    try {
      await tester.tap(find.text(l10n.reset.toUpperCase()));
      await tester.pumpAndSettle();
      await facade.save(ShortcutSelection([Shortcut.exchange]));
      await tester.tap(find.text(l10n.undo));
      await tester.pumpAndSettle();
      expect(homeValue(storage.value), '["exchange"]');
    } finally {
      await clearNotice(tester);
    }
  });

  testWidgets(
    'unavailable Pay is hidden without a write and survives a visible edit',
    (tester) async {
      final storage = _EditorStorage()
        ..value = '{"home":["pay","map","transfer"],"more":[]}';
      await openEditor(
        tester,
        createShortcutsCubit(
          storage: storage,
          warning: (_) {},
          exchangeVisible: Stream.value(false),
        ),
      );
      final l10n = localizations(tester);
      expect(find.text(l10n.pay), findsNothing);
      expect(storage.writes, 0);
      expect(homeValue(storage.value), '["pay","map","transfer"]');
      await semanticMove(tester, Shortcut.map, l10n.moveToMore);
      await tester.pumpAndSettle();
      expect(homeValue(storage.value), '["pay","transfer"]');
      expect(find.text(l10n.transfer), findsOneWidget);
    },
  );

  testWidgets('fourth selection stays in More after removing one Home action', (
    tester,
  ) async {
    final storage = _EditorStorage()
      ..value =
          '{"home":["map","transfer","exchange","toggleAmounts"],"more":[]}';
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final l10n = localizations(tester);
    expect(
      homeValue(storage.value),
      '["map","transfer","exchange","toggleAmounts"]',
    );
    await semanticMove(tester, Shortcut.map, l10n.moveToMore);
    await tester.pumpAndSettle();
    expect(homeValue(storage.value), '["transfer","exchange"]');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('toggleAmounts')),
      120,
    );
    expect(find.byKey(const ValueKey('toggleAmounts')), findsOneWidget);
  });

  testWidgets('editor opens in a bottom sheet and closes via Close or scrim', (
    tester,
  ) async {
    final facade = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: Stream.value(true),
      exchangeEntry: Stream.value(true),
    );
    addTearDown(facade.close);
    await openEditor(tester, facade);
    final l10n = localizations(tester);
    expect(find.byType(BullBottomSheet), findsOneWidget);
    expect(find.byType(BullSheetContent), findsOneWidget);
    expect(find.byType(BullTopBar), findsNothing);
    expect(
      ModalRoute.of(tester.element(find.byType(ShortcutsCustomizationView))),
      isA<ModalBottomSheetRoute<void>>(),
    );
    await tester.tap(find.byTooltip(l10n.close));
    await tester.pumpAndSettle();
    expect(find.byType(ShortcutsCustomizationView), findsNothing);

    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    expect(find.byType(ShortcutsCustomizationView), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(ShortcutsCustomizationView), findsNothing);
  });
}

void stressEditorTests() {
  for (final locale in ['en', 'fr']) {
    for (final count in [0, 1, 4, 9]) {
      for (final dark in [false, true]) {
        testWidgets('editor $locale $count choices dark=$dark at 200 percent', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(320, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final storage = MemoryStorage()
            ..value =
                '[${Shortcut.values.take(count).map((a) => '"${a.id}"').join(',')}]';
          await openEditor(
            tester,
            createShortcutsCubit(
              storage: storage,
              warning: (_) {},
              exchangeVisible: Stream.value(true),
              exchangeEntry: Stream.value(true),
            ),
            locale: Locale(locale),
            textScale: 2,
            dark: dark,
          );
          final l10n = localizations(tester);
          expect(
            tester.getRect(find.text(l10n.reset.toUpperCase())).bottom,
            lessThanOrEqualTo(800),
          );
          expect(
            tester.getRect(find.text(l10n.reset.toUpperCase())).top,
            greaterThan(0),
          );
          expect(find.text(l10n.onHome), findsOneWidget);
          await tester.scrollUntilVisible(find.text(l10n.inMore), 120);
          expect(find.text(l10n.inMore), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}

class _EditorStorage extends MemoryStorage {
  int writes = 0;
  int inFlight = 0;
  int maximumInFlight = 0;
  bool failRemove = false;
  Completer<void>? gate;

  @override
  Future<void> write(String key, String value) async {
    writes++;
    inFlight++;
    if (inFlight > maximumInFlight) maximumInFlight = inFlight;
    try {
      await gate?.future;
      await super.write(key, value);
    } finally {
      inFlight--;
    }
  }

  @override
  Future<void> remove(String key) async {
    if (failRemove) throw Exception('remove failed');
    await super.remove(key);
  }
}
