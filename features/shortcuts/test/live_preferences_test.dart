import 'dart:async';
import 'dart:convert';

import 'package:shortcuts/shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const available = {
    Shortcut.map,
    Shortcut.transfer,
    Shortcut.support,
    Shortcut.toggleAmounts,
  };

  test('stored selection projects three and retains its stored order', () {
    final selection = ShortcutSelection([
      Shortcut.pay,
      Shortcut.map,
      Shortcut.transfer,
      Shortcut.support,
      Shortcut.toggleAmounts,
    ]);
    final layout = ShortcutsLayout.resolve(
      available: available,

      selection: selection,
    );
    expect(layout.primary, [Shortcut.map, Shortcut.transfer, Shortcut.support]);
    expect(layout.more, [Shortcut.toggleAmounts]);
    expect(selection.actions, [
      Shortcut.pay,
      Shortcut.map,
      Shortcut.transfer,
      Shortcut.support,
      Shortcut.toggleAmounts,
    ]);
  });

  test('editing home preserves unavailable actions and drops surplus', () {
    final selection = ShortcutSelection([
      Shortcut.pay,
      Shortcut.map,
      Shortcut.exchange,
      Shortcut.transfer,
      Shortcut.support,
      Shortcut.toggleAmounts,
    ]);
    final demoted = ShortcutsEditorLayout(
      selection: selection,
      available: available,
    ).moveToMore(Shortcut.transfer);
    final edited = ShortcutsEditorLayout(
      selection: demoted,
      available: available,
    ).move(1, 0);
    expect(edited.actions, [
      Shortcut.pay,
      Shortcut.support,
      Shortcut.exchange,
      Shortcut.map,
    ]);
    expect(
      ShortcutsLayout.resolve(available: available, selection: edited).primary,
      [Shortcut.support, Shortcut.map],
    );
    expect(selection.actions, hasLength(6));
  });

  test('unavailable moves cannot alter the preference', () {
    final selection = ShortcutSelection([Shortcut.map]);
    final editor = ShortcutsEditorLayout(
      selection: selection,
      available: available,
    );
    expect(editor.moveToHome(Shortcut.pay), same(selection));
    expect(editor.moveToMore(Shortcut.pay), same(selection));
  });

  test('empty selection keeps Home empty without rewriting', () {
    final selection = ShortcutSelection([]);
    final layout = ShortcutsLayout.resolve(
      available: available,

      selection: selection,
    );
    expect(layout.primary, isEmpty);
    expect(selection.actions, isEmpty);
  });

  test(
    'save and reset are serialized and notify in completion order',
    () async {
      final storage = DelayedStorage();
      final facade = createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
      );
      final changes = <List<Shortcut>?>[];
      facade.stream
          .where((state) => !state.saving && state.revision > 0)
          .listen((state) => changes.add(state.selection?.actions));
      final save = facade.save(ShortcutSelection([Shortcut.map]));
      final reset = facade.reset();
      await Future<void>.delayed(Duration.zero);
      expect(storage.operations, ['write']);
      storage.completeNext();
      expect(await save, isA<Ok<void, ShortcutsFailure>>());
      await Future<void>.delayed(Duration.zero);
      expect(storage.operations, ['write', 'remove']);
      storage.completeNext();
      expect(await reset, isA<Ok<void, ShortcutsFailure>>());
      await Future<void>.delayed(Duration.zero);
      expect(changes, [
        [Shortcut.map],
        null,
      ]);
      expect(storage.value, isNull);
      facade.close();
    },
  );

  test('a failed write leaves state intact and the next write runs', () async {
    final storage = DelayedStorage();
    final facade = createShortcutsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: Stream.value(true),
    );
    final first = facade.save(ShortcutSelection([Shortcut.map]));
    final second = facade.save(ShortcutSelection([Shortcut.transfer]));
    await Future<void>.delayed(Duration.zero);
    expect(storage.operations, ['write']);
    storage.completeNext(fail: true);
    expect(await first, isA<Err<void, ShortcutsFailure>>());
    expect(facade.state.initialized, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(storage.operations, ['write', 'write']);
    storage.completeNext();
    expect(await second, isA<Ok<void, ShortcutsFailure>>());
    expect(facade.state.selection?.actions, [Shortcut.transfer]);
    expect(jsonDecode(storage.value ?? ''), {
      'home': ['transfer'],
      'more': [],
    });
    facade.close();
  });
}

class DelayedStorage implements ShortcutsStorage {
  String? value;
  final operations = <String>[];
  Completer<void>? pending;

  void completeNext({bool fail = false}) {
    final current = pending;
    if (current == null) throw StateError('No pending storage operation');
    pending = null;
    if (fail) {
      current.completeError(Exception('storage failed'));
    } else {
      current.complete();
    }
  }

  @override
  Future<String?> read(String key) async => value;

  @override
  Future<void> write(String key, String value) async {
    operations.add('write');
    final operation = Completer<void>();
    pending = operation;
    await operation.future;
    this.value = value;
  }

  @override
  Future<void> remove(String key) async {
    operations.add('remove');
    final operation = Completer<void>();
    pending = operation;
    await operation.future;
    value = null;
  }
}
