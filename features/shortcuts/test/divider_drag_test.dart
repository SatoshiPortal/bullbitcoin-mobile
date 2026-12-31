import 'dart:async';
import 'dart:convert';

import 'package:shortcuts/shortcuts.dart';
import 'package:bull_ui/bull_ui.dart' show BullIcon, BullShortcut;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'customization_test.dart'
    show openEditor, localizations, semanticMove, homeValue, clearNotice;
import 'shortcuts_test.dart' show MemoryStorage;

class _Storage extends MemoryStorage {
  int writes = 0;
  Completer<void>? pending;
  @override
  Future<void> write(String key, String value) async {
    writes++;
    await pending?.future;
    await super.write(key, value);
  }
}

void largeView(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<TestGesture> holdLabel(WidgetTester tester, Shortcut action) async {
  final tile = tester.getRect(find.byKey(ValueKey(action.id)));
  final gesture = await tester.startGesture(tile.center);
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 300));
  return gesture;
}

Future<void> dropAcrossDivider(
  WidgetTester tester,
  TestGesture gesture, {
  required bool home,
}) async {
  final target = find.byKey(ValueKey(home ? 'exchange' : 'pay'));
  // These tiles lie immediately above/below the fixed separator.
  await gesture.moveTo(tester.getRect(target).center);
  await tester.pump(const Duration(milliseconds: 350));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'tile long press gives haptic and a lifted tile, then drops into More',
    (tester) async {
      largeView(tester);
      final haptics = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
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
      final storage = _Storage();
      await openEditor(
        tester,
        createShortcutsCubit(
          storage: storage,
          warning: (_) {},
          exchangeVisible: Stream.value(true),
          exchangeEntry: Stream.value(true),
        ),
      );
      final gesture = await holdLabel(tester, Shortcut.transfer);
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      expect(
        find.byKey(const ValueKey('shortcut-drag-feedback')),
        findsOneWidget,
      );
      expect(storage.writes, 0);
      await dropAcrossDivider(tester, gesture, home: false);
      expect(homeValue(storage.value), '["history","exchange"]');
      expect(
        ((jsonDecode(storage.value ?? '{}') as Map)['more'] as List).first,
        'transfer',
      );
      expect(storage.writes, 1);
    },
  );

  testWidgets('dropping a More tile on a full Home ejects the old third', (
    tester,
  ) async {
    largeView(tester);
    final storage = _Storage();
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    final gesture = await holdLabel(tester, Shortcut.pay);
    await dropAcrossDivider(tester, gesture, home: true);
    expect(homeValue(storage.value), '["history","transfer","pay"]');
    expect(
      ((jsonDecode(storage.value ?? '{}') as Map)['more'] as List).first,
      'exchange',
    );
    expect(storage.writes, 1);
  });

  testWidgets(
    'failed physical drop restores both partitions and reports saveFailed',
    (tester) async {
      largeView(tester);
      final storage = _Storage()..failWrite = true;
      final facade = createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      );
      await openEditor(tester, facade);
      final l10n = localizations(tester);
      try {
        final gesture = await holdLabel(tester, Shortcut.transfer);
        await dropAcrossDivider(tester, gesture, home: false);
        expect(storage.value, isNull);
        expect(facade.state.selection, isNull);
        expect(find.text(l10n.saveFailed), findsOneWidget);
        final preview = tester.widgetList<BullShortcut>(
          find.byType(BullShortcut),
        );
        expect(preview.take(4).map((w) => w.label), [
          l10n.history,
          l10n.transfer,
          l10n.quickActionTrade,
          l10n.more,
        ]);
      } finally {
        await clearNotice(tester);
      }
    },
  );

  testWidgets('grid changes before a pending write completes', (tester) async {
    largeView(tester);
    final gate = Completer<void>();
    final storage = _Storage()..pending = gate;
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
    await semanticMove(tester, Shortcut.transfer, l10n.moveToMore);
    expect(storage.value, isNull);
    final preview = tester.widgetList<BullShortcut>(find.byType(BullShortcut));
    expect(preview.take(3).map((w) => w.label), [
      l10n.history,
      l10n.quickActionTrade,
      l10n.more,
    ]);
    gate.complete();
    await tester.pumpAndSettle();
    expect(homeValue(storage.value), '["history","exchange"]');
  });

  testWidgets('reset Undo restores explicit Home and More ordering', (
    tester,
  ) async {
    largeView(tester);
    final original = jsonEncode({
      'home': ['transfer'],
      'more': ['exchange', 'pay', 'map', 'toggleAmounts'],
    });
    final storage = _Storage()..value = original;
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
      expect(storage.value, original);
    } finally {
      await clearNotice(tester);
    }
  });

  testWidgets('separator has no drag target or named move actions', (
    tester,
  ) async {
    largeView(tester);
    final semantics = tester.ensureSemantics();
    final storage = _Storage();
    try {
      await openEditor(
        tester,
        createShortcutsCubit(
          storage: storage,
          warning: (_) {},
          exchangeVisible: Stream.value(true),
          exchangeEntry: Stream.value(true),
        ),
      );
      final divider = find.byKey(const ValueKey('shortcuts-divider'));
      expect(
        find.ancestor(
          of: divider,
          matching: find.byType(LongPressDraggable<Shortcut>),
        ),
        findsNothing,
      );
      expect(
        tester
                .getSemantics(divider)
                .getSemanticsData()
                .customSemanticsActionIds ??
            [],
        isEmpty,
      );
      await tester.longPress(divider);
      await tester.pumpAndSettle();
      expect(storage.writes, 0);
      expect(storage.value, isNull);
    } finally {
      semantics.dispose();
    }
  });

  for (final locale in ['en', 'fr']) {
    testWidgets(
      'short visible names with full accessible names and icons in $locale',
      (tester) async {
        largeView(tester);
        final semantics = tester.ensureSemantics();
        try {
          await openEditor(
            tester,
            createShortcutsCubit(
              storage: _Storage(),
              warning: (_) {},
              exchangeVisible: Stream.value(true),
              exchangeEntry: Stream.value(true),
            ),
            locale: Locale(locale),
          );
          final l10n = localizations(tester);
          final exchange = find.byKey(const ValueKey('exchange'));
          expect(
            find.descendant(
              of: exchange,
              matching: find.text(l10n.quickActionTrade),
            ),
            findsOneWidget,
          );
          final node = tester.getSemantics(
            find
                .descendant(
                  of: exchange,
                  matching: find.byType(Semantics),
                  matchRoot: true,
                )
                .first,
          );
          expect(node.label, l10n.quickActionTrade);
          expect(
            find.descendant(of: exchange, matching: find.byType(BullIcon)),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
      },
    );
    testWidgets('accessible up and down cross the fixed separator in $locale', (
      tester,
    ) async {
      largeView(tester);
      final storage = _Storage();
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
      await semanticMove(tester, Shortcut.exchange, l10n.moveDown);
      expect(homeValue(storage.value), '["history","transfer"]');
      expect(
        ((jsonDecode(storage.value ?? '{}') as Map)['more'] as List).first,
        'exchange',
      );
      await semanticMove(tester, Shortcut.exchange, l10n.moveUp);
      expect(homeValue(storage.value), '["history","transfer","exchange"]');
      expect(storage.writes, 2);
    });
  }
}
