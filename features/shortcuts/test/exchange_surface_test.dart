import 'customization_test.dart' show openEditor;

import 'package:shortcuts/shortcuts.dart';
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart' show BullShortcut;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// One value per key, as the app's preferences store them.
final class _KeyedStorage implements ShortcutsStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

ShortcutsCubit _exchange(ShortcutsStorage storage) => createShortcutsCubit(
  storage: storage,
  warning: (_) {},
  exchangeVisible: Stream.value(true),
  defaults: ShortcutsSurface.exchange.defaults,
  surface: ShortcutsSurface.exchange,
);

ShortcutsCubit _wallet(ShortcutsStorage storage) => createShortcutsCubit(
  storage: storage,
  warning: (_) {},
  exchangeVisible: Stream.value(true),
);

void main() {
  // A surface lists its actions by hand: a new action that no surface lists
  // would compile but never be offered, and its saved id would be ignored.
  test('every action is offered on at least one surface', () {
    final offered = {
      for (final surface in ShortcutsSurface.values) ...surface.actions,
    };

    expect(offered, Shortcut.values.toSet());
  });

  test('each surface orders all of its actions in More', () {
    for (final surface in ShortcutsSurface.values) {
      expect(surface.moreOrder.toSet(), surface.actions, reason: surface.name);
      expect(surface.actions, containsAll(surface.defaults));
    }
  });

  for (final surface in ShortcutsSurface.values) {
    for (final (section, raw) in [
      (
        'home',
        '{"home":["support","priceHistory","history"],'
            '"more":["transfer","pay"]}',
      ),
      (
        'more',
        '{"home":["support","history"],'
            '"more":["transfer","priceHistory","pay"]}',
      ),
    ]) {
      test(
        'ignores retired price history in ${surface.name} $section',
        () async {
          final key = surface.storageKey;
          final storage = _KeyedStorage()..values[key] = raw;
          final warnings = <String>[];
          final cubit = createShortcutsCubit(
            storage: storage,
            warning: warnings.add,
            exchangeVisible: Stream.value(true),
            defaults: surface.defaults,
            surface: surface,
          );
          addTearDown(cubit.close);

          final selection = await cubit.load();

          expect(selection?.actions, [Shortcut.support, Shortcut.history]);
          expect(selection?.more, [Shortcut.transfer, Shortcut.pay]);
          expect(warnings, isEmpty);
          expect(storage.values[key], raw);
        },
      );
    }
  }

  test('the Exchange home offers its own actions, trading first', () async {
    final cubit = _exchange(_KeyedStorage());
    addTearDown(cubit.close);
    await cubit.load();

    expect(cubit.state.available, ShortcutsSurface.exchange.actions);
    final layout = ShortcutsLayout.resolve(
      available: cubit.state.available,
      selection: cubit.state.selection,
      defaults: cubit.state.defaults,
      moreOrder: cubit.state.surface.moreOrder,
    );
    expect(layout.primary, [Shortcut.buy, Shortcut.sell, Shortcut.pay]);
    expect(layout.more, [
      Shortcut.transfer,
      Shortcut.history,
      Shortcut.support,
    ]);
  });

  test('Wallet Home never offers Buy or Sell', () async {
    final storage = _KeyedStorage()
      ..values[ShortcutsSurface.wallet.storageKey] =
          '{"home":["buy","history"],"more":["sell"]}';
    final cubit = _wallet(storage);
    addTearDown(cubit.close);

    final selection = await cubit.load();

    expect(cubit.state.available, isNot(contains(Shortcut.buy)));
    expect(cubit.state.available, isNot(contains(Shortcut.sell)));
    expect(selection?.actions, [Shortcut.history]);
    expect(selection?.more, isEmpty);
  });

  test('each home saves its own choice', () async {
    final storage = _KeyedStorage();
    final wallet = _wallet(storage);
    final exchange = _exchange(storage);
    addTearDown(wallet.close);
    addTearDown(exchange.close);
    await wallet.load();
    await exchange.load();

    await exchange.save(ShortcutSelection([Shortcut.history, Shortcut.buy]));

    expect(storage.values, {
      'exchange_quick_actions': '{"home":["history","buy"],"more":[]}',
    });
    expect(wallet.state.selection, isNull);
    final reloaded = _exchange(storage);
    addTearDown(reloaded.close);
    final selection = await reloaded.load();
    expect(selection?.actions, [Shortcut.history, Shortcut.buy]);
  });

  test('the Exchange home ignores actions only Wallet Home offers', () async {
    final storage = _KeyedStorage()
      ..values[ShortcutsSurface.exchange.storageKey] =
          '{"home":["map","buy"],"more":["toggleAmounts"]}';
    final cubit = _exchange(storage);
    addTearDown(cubit.close);

    final selection = await cubit.load();

    expect(selection?.actions, [Shortcut.buy]);
    expect(selection?.more, isEmpty);
  });

  testWidgets('the Exchange More sheet lists the rest and offers Edit', (
    tester,
  ) async {
    final cubit = _exchange(_KeyedStorage());
    addTearDown(cubit.close);
    final picked = <Shortcut>[];
    var customized = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [ShortcutsLocalizations.delegate],
        home: Scaffold(
          body: ShortcutsRow(
            cubit: cubit,
            onAction: picked.add,
            onCustomize: () => customized++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bar = tester
        .widgetList<BullShortcut>(find.byType(BullShortcut))
        .map((action) => action.label);
    expect(bar, ['Buy', 'Sell', 'Pay', 'More']);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    for (final label in ['Swap', 'Activity', 'Support']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Price history'), findsNothing);
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(picked, [Shortcut.history]);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(customized, 1);
  });

  testWidgets('the Exchange editor speaks of the Exchange home', (
    tester,
  ) async {
    final cubit = _exchange(_KeyedStorage());
    addTearDown(cubit.close);

    await openEditor(tester, cubit);

    expect(find.text('On Exchange'), findsOneWidget);
    expect(find.text('On Home'), findsNothing);
    expect(
      find.text(
        'Touch and hold an action to move it. Exchange holds up to 3 actions.',
      ),
      findsOneWidget,
    );
    for (final label in ['Buy', 'Sell', 'Pay', 'Swap', 'Activity']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });
}
