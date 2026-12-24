import 'customization_test.dart'
    show openEditor, localizations, semanticMove, homeValue;

import 'dart:async';

import 'package:shortcuts/shortcuts.dart';
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullListRow,
        BullSheetContent,
        BullShortcut,
        BullTextLink,
        BullAmountScope,
        BullAmountSnapshot,
        BullIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'shortcuts_test.dart' show MemoryStorage;

void main() {
  testWidgets(
    'a disabled Exchange leaves no shortcut, including in More and the editor',
    (tester) async {
      final storage = MemoryStorage()
        ..value = '{"home":["history","exchange","transfer"],"more":[]}';
      final entry = StreamController<bool>.broadcast();
      final cubit = createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(false),
        exchangeEntry: entry.stream,
      );
      addTearDown(entry.close);
      addTearDown(cubit.close);
      final invoked = <Shortcut>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [ShortcutsLocalizations.delegate],
          home: Scaffold(
            body: Builder(
              builder: (context) => ShortcutsRow(
                cubit: cubit,
                onAction: invoked.add,
                onCustomize: () =>
                    ShortcutsCustomizationSheet.show(context, cubit: cubit),
              ),
            ),
          ),
        ),
      );
      entry.add(false);
      await tester.pumpAndSettle();
      final exchange = find.byWidgetPredicate(
        (widget) => widget is BullShortcut && widget.label == 'Exchange',
      );
      expect(exchange, findsNothing);
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      expect(find.text('Exchange'), findsNothing);
      expect(find.text('Exchange is off'), findsNothing);
      expect(find.bySemanticsLabel('Activate'), findsNothing);
      expect(find.byTooltip('Dismiss'), findsNothing);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.byType(ShortcutsCustomizationView), findsOne);
      expect(find.byKey(const ValueKey('exchange')), findsNothing);
      expect(find.text('Exchange'), findsNothing);
      expect(find.bySemanticsLabel('Exchange'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      entry.add(true);
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<BullShortcut>(find.byType(BullShortcut))
            .map((tile) => tile.label),
        ['Activity', 'Exchange', 'Swap', 'More'],
      );
      expect(
        storage.value,
        '{"home":["history","exchange","transfer"],"more":[]}',
      );
      await tester.tap(exchange);
      expect(invoked, [Shortcut.exchange]);
    },
  );

  for (final pinned in [false, true]) {
    testWidgets(
      'unread support messages show on ${pinned ? 'Support' : 'More'}',
      (tester) async {
        final cubit = createShortcutsCubit(
          storage: MemoryStorage(),
          warning: (_) {},
          exchangeVisible: Stream.value(false),
        );
        addTearDown(cubit.close);
        await cubit.save(
          ShortcutSelection([pinned ? Shortcut.support : Shortcut.history]),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: const [ShortcutsLocalizations.delegate],
            home: Scaffold(
              body: ShortcutsRow(
                cubit: cubit,
                onAction: (_) {},
                onCustomize: () {},
                unreadSupportMessages: 3,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        int badge(String label) => tester
            .widget<BullShortcut>(
              find.byWidgetPredicate(
                (widget) => widget is BullShortcut && widget.label == label,
              ),
            )
            .badgeCount;

        expect(badge('More'), pinned ? 0 : 3);
        if (pinned) {
          expect(badge('Support'), 3);
          expect(find.text('3'), findsOneWidget);
        } else {
          await tester.tap(find.text('More'));
          await tester.pumpAndSettle();
          // Prototype `ex-more`: the row carries a "3 new" pill.
          expect(find.text('3 NEW'), findsOneWidget);
        }
      },
    );
  }

  for (final pinned in [false, true]) {
    testWidgets('amount visibility toggles in ${pinned ? 'Home' : 'More'}', (
      tester,
    ) async {
      final cubit = createShortcutsCubit(
        storage: MemoryStorage(),
        warning: (_) {},
        exchangeVisible: Stream.value(false),
      );
      addTearDown(cubit.close);
      if (pinned) {
        await cubit.save(ShortcutSelection([Shortcut.toggleAmounts]));
      }
      var hidden = false;
      var calls = 0;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => BullAmountScope(
            snapshot: BullAmountSnapshot(
              unit: BitcoinUnit.btc,
              hideAmounts: hidden,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: MaterialApp(
              theme: ThemeData(extensions: testBullExtensions),
              localizationsDelegates: const [ShortcutsLocalizations.delegate],
              home: Scaffold(
                body: ShortcutsRow(
                  cubit: cubit,
                  onAction: (action) {
                    expect(action, Shortcut.toggleAmounts);
                    calls++;
                    setState(() => hidden = !hidden);
                  },
                  onCustomize: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Hide', 'Show']) {
        if (!pinned) {
          await tester.tap(find.text('More'));
          await tester.pumpAndSettle();
        }
        final Finder control;
        if (pinned) {
          control = find.byWidgetPredicate(
            (widget) => widget is BullShortcut && widget.label == label,
          );
          expect(
            tester.widget<BullShortcut>(control).semanticLabel,
            '$label amounts',
          );
          expect(
            tester.widget<BullShortcut>(control).icon,
            BullIcons.currencyBitcoin,
          );
        } else {
          // A More row has room for the full name.
          control = find.byWidgetPredicate(
            (widget) =>
                widget is BullListRow && widget.title == '$label amounts',
          );
          expect(
            tester.widget<BullListRow>(control).icon,
            BullIcons.currencyBitcoin,
          );
        }
        await tester.tap(control);
        await tester.pumpAndSettle();
      }
      expect(calls, 2);
      expect(hidden, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('More shows the complement and dispatches the chosen action', (
    tester,
  ) async {
    final facade = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: Stream.value(true),
      exchangeEntry: Stream.value(true),
    );
    Shortcut? chosen;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [ShortcutsLocalizations.delegate],
        home: Scaffold(
          body: ShortcutsRow(
            cubit: facade,
            onAction: (action) => chosen = action,
            onCustomize: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('More'), findsOneWidget);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    // Prototype `ex-more`: the standard sheet heading, a bold Edit link.
    final sheet = find.byType(BullSheetContent);
    expect(tester.widget<BullSheetContent>(sheet).title, 'More');
    final edit = find.byType(BullTextLink);
    expect(tester.widget<BullTextLink>(edit).text, 'Edit');
    expect(tester.widget<BullTextLink>(edit).bold, isTrue);
    expect(find.text('Exchange'), findsOneWidget);
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();
    expect(chosen, Shortcut.pay);
  });

  testWidgets('More remains available when exchange is hidden', (tester) async {
    final facade = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: Stream.value(false),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [ShortcutsLocalizations.delegate],
        home: Scaffold(
          body: ShortcutsRow(
            cubit: facade,
            onAction: (_) {},
            onCustomize: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('More'), findsOneWidget);
  });

  testWidgets('customization autosaves without closing the editor', (
    tester,
  ) async {
    final storage = MemoryStorage();
    final facade = createShortcutsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: Stream.value(true),
    );
    await openEditor(tester, facade);
    final l10n = localizations(tester);
    await semanticMove(tester, Shortcut.support, l10n.moveToMore);
    await tester.pumpAndSettle();
    expect(homeValue(storage.value), '["history","transfer"]');
    expect(find.byType(ShortcutsCustomizationView), findsOneWidget);
  });
  testWidgets('four cells stay on one line at 360 pixels with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final facade = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: Stream.value(true),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [ShortcutsLocalizations.delegate],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: Scaffold(
          body: ShortcutsRow(
            cubit: facade,
            onAction: (_) {},
            onCustomize: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final buttons = find.byType(BullShortcut);
    expect(buttons, findsNWidgets(4));
    final y = tester.getCenter(buttons.first).dy;
    for (var index = 1; index < 4; index++) {
      expect(tester.getCenter(buttons.at(index)).dy, closeTo(y, 0.01));
    }
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final locale in [const Locale('es'), const Locale('fr')]) {
    testWidgets('localizations support ${locale.languageCode}', (tester) async {
      final facade = createShortcutsCubit(
        storage: MemoryStorage(),
        warning: (_) {},
        exchangeVisible: Stream.value(true),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          locale: locale,
          supportedLocales: const [Locale('es'), Locale('fr')],
          localizationsDelegates: const [
            ShortcutsFallbackDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: ShortcutsRow(
              cubit: facade,
              onAction: (_) {},
              onCustomize: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(locale.languageCode == 'fr' ? 'Aide' : 'Support'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
