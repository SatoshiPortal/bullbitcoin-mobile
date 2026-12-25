import 'dart:async';

import 'package:shortcuts/shortcuts.dart';
import 'package:shortcuts/setup.dart';
import 'package:flutter_test/flutter_test.dart';

const _choices = 'quick_actions';

final class _Storage implements ShortcutsStorage {
  final reads = <String>[];

  @override
  Future<String?> read(String key) async {
    reads.add(key);
    return null;
  }

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> remove(String key) async {}
}

final class _Source {
  var creations = 0;
  var listens = 0;
  var cancels = 0;
  late final events = StreamController<bool>.broadcast(
    onListen: () => listens++,
    onCancel: () => cancels++,
  );

  Stream<bool> create() {
    creations++;
    return events.stream;
  }

  (int, int, int) get counts => (creations, listens, cancels);
}

void main() {
  late _Storage storage;
  late _Source trading;
  late _Source entry;
  late ShortcutsFeature owner;

  setUp(() {
    storage = _Storage();
    trading = _Source();
    entry = _Source();
    owner = ShortcutsFeature.mount(
      storage: storage,
      isIOS: true,
      warning: (_) {},
      exchangeVisible: trading.create,
      exchangeEntry: entry.create,
    );
  });

  tearDown(() async {
    await owner.close();
    await Future.wait([trading.events.close(), entry.events.close()]);
  });

  for (final choices in [false, true]) {
    test('closes only instantiated cubits (choices: $choices)', () async {
      expect(trading.counts, (0, 0, 0));
      expect(entry.counts, (0, 0, 0));
      expect(storage.reads, isEmpty);

      final actions = choices ? owner.shortcuts : null;
      if (actions != null) {
        expect(actions, same(owner.shortcuts));
        expect(actions.state.defaults, ShortcutsLayout.iosDefaults);
      }
      expect(storage.reads, isEmpty);
      final closed = owner.close();
      expect(owner.close(), same(closed));
      await closed;

      expect(trading.counts, choices ? (1, 1, 1) : (0, 0, 0));
      expect(entry.counts, choices ? (1, 1, 1) : (0, 0, 0));
      expect(actions?.isClosed, choices ? true : null);
      expect(() => owner.shortcuts, throwsStateError);
    });
  }

  test('the Exchange home row is created on first use and closed', () async {
    final exchange = owner.exchangeShortcuts;

    expect(exchange, same(owner.exchangeShortcuts));
    expect(exchange.state.surface, ShortcutsSurface.exchange);
    expect(exchange.state.defaults, ShortcutsSurface.exchange.defaults);
    // Wallet Home's sources stay untouched: the Exchange home needs none.
    expect(trading.counts, (0, 0, 0));
    await exchange.load();
    expect(storage.reads, [ShortcutsSurface.exchange.storageKey]);

    await owner.close();
    expect(exchange.isClosed, isTrue);
    expect(() => owner.exchangeShortcuts, throwsStateError);
  });

  test('preload reads choices once after visibility', () async {
    final pending = owner.preload();
    expect(storage.reads, isEmpty);
    expect(trading.counts, (1, 1, 0));
    expect(entry.counts, (1, 1, 0));
    trading.events.add(false);
    await pending;
    await owner.shortcuts.load();
    expect(owner.shortcuts.state.initialized, isTrue);
    expect(storage.reads, [_choices]);
  });

  test(
    'closing a preload suspended on visibility does not read choices',
    () async {
      final pending = owner.preload();
      expect(trading.counts, (1, 1, 0));
      expect(storage.reads, isEmpty);
      await owner.close();
      await pending;
      trading.events.add(true);
      await Future<void>.delayed(Duration.zero);
      expect(storage.reads, isEmpty);
      expect(trading.counts, (1, 1, 1));
      expect(entry.counts, (1, 1, 1));
    },
  );
}
