import 'dart:async';

import 'package:shortcuts/shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'shortcuts_test.dart' show MemoryStorage;

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('initial load waits for the host visibility snapshot', () async {
    final visibility = StreamController<bool>();
    final cubit = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: visibility.stream,
    );
    addTearDown(cubit.close);
    addTearDown(visibility.close);
    var loaded = false;
    final load = cubit.load().then((_) => loaded = true);
    await Future<void>.delayed(Duration.zero);
    expect(loaded, isFalse);
    visibility.add(true);
    await load;
    expect(cubit.state.available, contains(Shortcut.pay));
  });

  test('a null stored selection drafts the injected defaults', () async {
    const injected = [Shortcut.toggleAmounts, Shortcut.map, Shortcut.transfer];
    final cubit = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: const Stream.empty(),
      defaults: injected,
    );
    addTearDown(cubit.close);
    await cubit.load();
    expect(cubit.state.defaults, injected);
    expect(cubit.state.selection, isNull);
    expect(cubit.state.draft?.actions, injected);
  });

  test(
    'failed save restores the draft and keeps the confirmed selection',
    () async {
      final storage = MemoryStorage();
      final cubit = createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: const Stream.empty(),
      );
      await cubit.load();
      final initial = cubit.state.draft?.actions;
      expect(initial, isNotNull);
      storage.failWrite = true;
      await cubit.save(ShortcutSelection([Shortcut.pay]));
      expect(cubit.state.selection, isNull);
      expect(cubit.state.draft?.actions, initial);
      expect(cubit.state.saving, isFalse);
      await cubit.close();
    },
  );

  test('failed save during load still completes initialization', () async {
    final storage = DelayedReadStorage()..failWrite = true;
    final cubit = createShortcutsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: const Stream.empty(),
    );
    final load = cubit.load();
    await cubit.save(ShortcutSelection([Shortcut.pay]));
    storage.firstRead.complete(null);
    await load;
    expect(cubit.state.initialized, isTrue);
    expect(cubit.state.draft?.actions, ShortcutsLayout.defaults);
    await cubit.close();
  });

  test('exchange visibility updates available actions', () async {
    final visibility = StreamController<bool>();
    final cubit = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: visibility.stream,
    );
    visibility.add(false);
    await cubit.load();
    visibility.add(true);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.available, contains(Shortcut.pay));
    expect(cubit.state.available, isNot(contains(Shortcut.exchange)));
    visibility.add(false);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.available, isNot(contains(Shortcut.pay)));
    await cubit.close();
    await visibility.close();
  });

  const exchangeOnly = {Shortcut.pay};
  const exchangeActions = {...exchangeOnly, Shortcut.exchange};

  Future<Set<Shortcut>> availableFor({
    required bool visible,
    Stream<bool>? entry,
  }) async {
    final cubit = entry == null
        ? createShortcutsCubit(
            storage: MemoryStorage(),
            warning: (_) {},
            exchangeVisible: Stream.value(visible),
          )
        : createShortcutsCubit(
            storage: MemoryStorage(),
            warning: (_) {},
            exchangeVisible: Stream.value(visible),
            exchangeEntry: entry,
          );
    addTearDown(cubit.close);
    await cubit.load();
    await Future<void>.delayed(Duration.zero);
    return cubit.state.available;
  }

  test(
    'a hidden exchange without an entry hides every exchange action',
    () async {
      for (final entry in [null, Stream.value(false)]) {
        final available = await availableFor(visible: false, entry: entry);
        expect(available.intersection(exchangeActions), isEmpty);
        expect(
          available,
          ShortcutsSurface.wallet.actions.toList().toSet().difference(
            exchangeActions,
          ),
        );
      }
    },
  );

  test('an exchange entry alone only offers the exchange action', () async {
    final available = await availableFor(
      visible: false,
      entry: Stream.value(true),
    );
    expect(available, contains(Shortcut.exchange));
    expect(available.intersection(exchangeOnly), isEmpty);
    expect(
      available,
      ShortcutsSurface.wallet.actions.toList().toSet().difference(exchangeOnly),
    );
  });

  test(
    'trading visibility does not make the exchange entry available',
    () async {
      final available = await availableFor(
        visible: true,
        entry: Stream.value(false),
      );
      expect(available, contains(Shortcut.pay));
      expect(available, isNot(contains(Shortcut.exchange)));
    },
  );

  test('withdrawing the exchange entry hides the exchange action', () async {
    final entry = StreamController<bool>();
    final cubit = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: Stream.value(false),
      exchangeEntry: entry.stream,
    );
    addTearDown(cubit.close);
    addTearDown(entry.close);
    await cubit.load();
    entry.add(true);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.available, contains(Shortcut.exchange));
    entry.add(false);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.available, isNot(contains(Shortcut.exchange)));
  });

  for (final pinned in [true, false]) {
    test(
      'disabling and editing preserves Exchange placement (pinned=$pinned)',
      () async {
        final entry = StreamController<bool>();
        final storage = MemoryStorage()
          ..value = pinned
              ? '{"home":["history","exchange","support"],"more":["map"]}'
              : '{"home":["history","support"],"more":["map","exchange"]}';
        final cubit = createShortcutsCubit(
          storage: storage,
          warning: (_) {},
          exchangeVisible: Stream.value(false),
          exchangeEntry: entry.stream,
        );
        addTearDown(entry.close);
        addTearDown(cubit.close);
        entry.add(true);
        await cubit.load();
        await _settle();
        ShortcutsLayout layout() => ShortcutsLayout.resolve(
          available: cubit.state.available,
          selection: cubit.state.selection,
        );
        expect(
          (pinned ? layout().primary : layout().more)[1],
          Shortcut.exchange,
        );
        final before = storage.value;
        entry.add(false);
        await _settle();
        expect([
          ...layout().primary,
          ...layout().more,
        ], isNot(contains(Shortcut.exchange)));
        expect(storage.value, before);
        final selection = cubit.state.selection;
        expect(selection, isNotNull);
        if (selection == null) return;
        final editor = ShortcutsEditorLayout(
          selection: selection,
          available: cubit.state.available,
        );
        await cubit.save(editor.move(0, 1));
        entry.add(true);
        await _settle();
        expect(
          (pinned ? layout().primary : layout().more)[1],
          Shortcut.exchange,
        );
        expect(layout().primary.first, Shortcut.support);
      },
    );
  }
}

class DelayedReadStorage extends MemoryStorage {
  final firstRead = Completer<String?>();
  var reads = 0;

  @override
  Future<String?> read(String key) {
    reads++;
    return reads == 1 ? firstRead.future : super.read(key);
  }
}
