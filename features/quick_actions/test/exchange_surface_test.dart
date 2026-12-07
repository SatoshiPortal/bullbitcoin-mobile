import 'customization_test.dart' show openEditor;

import 'package:bull_quick_actions/bull_quick_actions.dart';
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart' show BullQuickAction;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// One value per key, as the app's preferences store them.
final class _KeyedStorage implements QuickActionsStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

QuickActionsCubit _exchange(QuickActionsStorage storage) =>
    createQuickActionsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: Stream.value(true),
      defaults: QuickActionsSurface.exchange.defaults,
      surface: QuickActionsSurface.exchange,
    );

QuickActionsCubit _wallet(QuickActionsStorage storage) =>
    createQuickActionsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: Stream.value(true),
    );

void main() {
  // A surface lists its actions by hand: a new action that no surface lists
  // would compile but never be offered, and its saved id would be ignored.
  test('every action is offered on at least one surface', () {
    final offered = {
      for (final surface in QuickActionsSurface.values) ...surface.actions,
    };

    expect(offered, QuickAction.values.toSet());
  });

  test('each surface orders all of its actions in More', () {
    for (final surface in QuickActionsSurface.values) {
      expect(surface.moreOrder.toSet(), surface.actions, reason: surface.name);
      expect(surface.actions, containsAll(surface.defaults));
    }
  });

  test('the Exchange home offers its own actions, trading first', () async {
    final cubit = _exchange(_KeyedStorage());
    addTearDown(cubit.close);
    await cubit.load();

    expect(cubit.state.available, QuickActionsSurface.exchange.actions);
    final layout = QuickActionsLayout.resolve(
      available: cubit.state.available,
      selection: cubit.state.selection,
      defaults: cubit.state.defaults,
      moreOrder: cubit.state.surface.moreOrder,
    );
    expect(layout.primary, [
      QuickAction.buy,
      QuickAction.sell,
      QuickAction.pay,
    ]);
    expect(layout.more, [
      QuickAction.transfer,
      QuickAction.history,
      QuickAction.support,
      QuickAction.priceHistory,
    ]);
  });

  test('Wallet Home never offers Buy or Sell', () async {
    final storage = _KeyedStorage()
      ..values[QuickActionsSurface.wallet.storageKey] =
          '{"home":["buy","history"],"more":["sell"]}';
    final cubit = _wallet(storage);
    addTearDown(cubit.close);

    final selection = await cubit.load();

    expect(cubit.state.available, isNot(contains(QuickAction.buy)));
    expect(cubit.state.available, isNot(contains(QuickAction.sell)));
    expect(selection?.actions, [QuickAction.history]);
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

    await exchange.save(
      QuickActionSelection([QuickAction.history, QuickAction.buy]),
    );

    expect(storage.values.keys, [QuickActionsSurface.exchange.storageKey]);
    expect(wallet.state.selection, isNull);
    final reloaded = _exchange(storage);
    addTearDown(reloaded.close);
    final selection = await reloaded.load();
    expect(selection?.actions, [QuickAction.history, QuickAction.buy]);
  });

  test('the Exchange home ignores actions only Wallet Home offers', () async {
    final storage = _KeyedStorage()
      ..values[QuickActionsSurface.exchange.storageKey] =
          '{"home":["map","buy"],"more":["toggleAmounts"]}';
    final cubit = _exchange(storage);
    addTearDown(cubit.close);

    final selection = await cubit.load();

    expect(selection?.actions, [QuickAction.buy]);
    expect(selection?.more, isEmpty);
  });

  testWidgets('the Exchange More sheet lists the rest and offers Edit', (
    tester,
  ) async {
    final cubit = _exchange(_KeyedStorage());
    addTearDown(cubit.close);
    final picked = <QuickAction>[];
    var customized = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [QuickActionsLocalizations.delegate],
        home: Scaffold(
          body: QuickActionsRow(
            cubit: cubit,
            onAction: picked.add,
            onCustomize: () => customized++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bar = tester
        .widgetList<BullQuickAction>(find.byType(BullQuickAction))
        .map((action) => action.label);
    expect(bar, ['Buy', 'Sell', 'Pay', 'More']);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    for (final label in ['Swap', 'History', 'Support', 'Price']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(picked, [QuickAction.history]);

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
    for (final label in ['Buy', 'Sell', 'Pay', 'Swap', 'History']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });
}
