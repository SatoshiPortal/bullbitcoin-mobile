import 'dart:convert';

import 'package:shortcuts/shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Wallet Home's actions; the Exchange home has its own surface.
  final all = ShortcutsSurface.wallet.actions.toList();
  const defaults = [
    Shortcut.history,
    Shortcut.transfer,
    Shortcut.support,
    Shortcut.toggleAmounts,
  ];

  test('automatic layout uses defaults and canonical complement', () {
    final layout = ShortcutsLayout.resolve(available: all.toSet());
    expect(layout.primary, defaults.take(3));
    expect(layout.more, [
      Shortcut.pay,
      Shortcut.exchange,
      Shortcut.toggleAmounts,
      Shortcut.priceHistory,
      Shortcut.map,
    ]);
    final disabled = ShortcutsLayout.resolve(available: defaults.toSet());
    expect(disabled.primary, defaults.take(3));
    expect(disabled.more, [Shortcut.toggleAmounts]);
  });

  test('injected defaults drive the row and its complement in More', () {
    const injected = [Shortcut.toggleAmounts, Shortcut.map, Shortcut.transfer];
    final layout = ShortcutsLayout.resolve(
      available: all.toSet(),
      defaults: injected,
    );
    expect(layout.primary, injected);
    expect(layout.more, contains(Shortcut.support));
    expect(layout.more, isNot(contains(Shortcut.toggleAmounts)));
    expect(layout.more, isNot(contains(Shortcut.map)));
    expect(layout.more, isNot(contains(Shortcut.transfer)));
  });

  test('the catalogue has eight actions and iOS shares the default row', () {
    expect(all, hasLength(8));
    expect(all.map((action) => action.id), isNot(contains('buy')));
    expect(all.map((action) => action.id), isNot(contains('sell')));
    expect(all.map((action) => action.id), isNot(contains('settings')));
    expect(ShortcutsLayout.defaults, [
      Shortcut.history,
      Shortcut.transfer,
      Shortcut.support,
    ]);
    expect(ShortcutsLayout.iosDefaults, ShortcutsLayout.defaults);
    expect(ShortcutsLayout.moreOrder.toSet(), all.toSet());
  });

  test('unavailable custom actions retain their position when restored', () {
    final selection = ShortcutSelection([
      Shortcut.pay,
      Shortcut.transfer,
      Shortcut.support,
    ]);
    final unavailable = ShortcutsLayout.resolve(
      available: defaults.toSet(),

      selection: selection,
    );
    expect(unavailable.primary, [Shortcut.transfer, Shortcut.support]);
    expect(unavailable.more, [Shortcut.toggleAmounts, Shortcut.history]);
    final restored = ShortcutsLayout.resolve(
      available: all.toSet(),

      selection: selection,
    );
    expect(restored.primary, [
      Shortcut.pay,
      Shortcut.transfer,
      Shortcut.support,
    ]);
  });

  test(
    'reordered hidden favorites retain their new positions when available',
    () {
      final reordered = ShortcutSelection([
        Shortcut.transfer,
        Shortcut.exchange,
        Shortcut.support,
        Shortcut.pay,
      ]);
      final hidden = ShortcutsLayout.resolve(
        available: defaults.toSet(),

        selection: reordered,
      );
      expect(hidden.primary, [Shortcut.transfer, Shortcut.support]);
      expect(reordered.actions, [
        Shortcut.transfer,
        Shortcut.exchange,
        Shortcut.support,
        Shortcut.pay,
      ]);
      final restored = ShortcutsLayout.resolve(
        available: reordered.actions.toSet(),

        selection: reordered,
      );
      expect(restored.primary, reordered.actions.take(3));
      expect(restored.more, [Shortcut.pay]);
    },
  );

  test('empty custom selection is distinct from automatic', () {
    final layout = ShortcutsLayout.resolve(
      available: defaults.toSet(),

      selection: ShortcutSelection([]),
    );
    expect(layout.primary, isEmpty);
    expect(layout.more, [
      Shortcut.toggleAmounts,
      Shortcut.support,
      Shortcut.transfer,
      Shortcut.history,
    ]);
  });

  test('more includes overflow favorites in canonical order', () {
    final selected = ShortcutSelection([
      Shortcut.exchange,
      Shortcut.pay,
      Shortcut.map,
      Shortcut.toggleAmounts,
      Shortcut.history,
    ]);
    final layout = ShortcutsLayout.resolve(
      available: selected.actions.toSet(),

      selection: selected,
    );
    expect(layout.primary, [Shortcut.exchange, Shortcut.pay, Shortcut.map]);
    expect(layout.more, [Shortcut.toggleAmounts, Shortcut.history]);
    expect(selected.actions, hasLength(5));
  });

  test('selection rejects duplicates while allowing more than four', () {
    expect(
      () => ShortcutSelection([Shortcut.pay, Shortcut.pay]),
      throwsArgumentError,
    );
    expect(ShortcutSelection(all.take(5)).actions, hasLength(5));
  });

  test(
    'preference ignores unknown IDs without rewriting and reset removes it',
    () async {
      final storage = MemoryStorage()
        ..value = jsonEncode({
          'home': ['pay', 'future', 'map'],
          'more': [],
        });
      final facade = createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
      );
      expect((await facade.load())?.actions, [Shortcut.pay, Shortcut.map]);
      expect(
        storage.value,
        jsonEncode({
          'home': ['pay', 'future', 'map'],
          'more': [],
        }),
      );
      expect(await facade.reset(), isA<Ok<void, ShortcutsFailure>>());
      expect(storage.value, isNull);
    },
  );

  test('retired buy and sell ids are ignored without rewriting', () async {
    const raw = '{"home":["map","buy","transfer"],"more":["sell","settings"]}';
    final storage = MemoryStorage()..value = raw;
    final cubit = createShortcutsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: Stream.value(true),
    );
    addTearDown(cubit.close);
    final selection = await cubit.load();
    expect(selection?.actions, [Shortcut.map, Shortcut.transfer]);
    expect(selection?.more, isEmpty);
    expect(storage.value, raw);
  });

  test('a stored support-only selection keeps Support alone on Home', () async {
    final storage = MemoryStorage()..value = '{"home":["support"],"more":[]}';
    final cubit = createShortcutsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: Stream.value(false),
    );
    addTearDown(cubit.close);
    final selection = await cubit.load();
    final layout = ShortcutsLayout.resolve(
      available: cubit.state.available,
      selection: selection,
    );
    expect(layout.primary, [Shortcut.support]);
    expect(layout.more, contains(Shortcut.history));
    expect(storage.value, '{"home":["support"],"more":[]}');
  });

  test('invalid preference falls back without rewriting and warns', () async {
    final storage = MemoryStorage()..value = '{';
    final warnings = <String>[];
    final facade = createShortcutsCubit(
      storage: storage,
      warning: warnings.add,
      exchangeVisible: Stream.value(true),
    );
    expect(await facade.load(), isNull);
    expect(storage.value, '{');
    expect(warnings, hasLength(1));
  });

  test(
    'save failure is a value and leaves existing preference intact',
    () async {
      final storage = MemoryStorage()
        ..value = 'existing'
        ..failWrite = true;
      final facade = createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
      );
      expect(
        await facade.save(ShortcutSelection([])),
        isA<Err<void, ShortcutsFailure>>(),
      );
      expect(storage.value, 'existing');
    },
  );
}

class MemoryStorage implements ShortcutsStorage {
  String? value;
  bool failWrite = false;

  @override
  Future<String?> read(String key) async => value;
  @override
  Future<void> remove(String key) async {
    value = null;
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrite) throw Exception('write failed');
    this.value = value;
  }
}
