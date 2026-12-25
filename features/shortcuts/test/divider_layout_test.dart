import 'dart:convert';

import 'package:shortcuts/shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeStorage implements ShortcutsStorage {
  String? value;
  int writes = 0;
  bool failWrite = false;

  @override
  Future<String?> read(String key) async => value;

  @override
  Future<void> write(String key, String value) async {
    if (failWrite) throw Exception('write failed');
    writes++;
    this.value = value;
  }

  @override
  Future<void> remove(String key) async => value = null;
}

void main() {
  const map = Shortcut.map;
  const transfer = Shortcut.transfer;
  const support = Shortcut.support;
  const history = Shortcut.history;
  const other = Shortcut.exchange;
  const pay = Shortcut.pay;
  const amounts = Shortcut.toggleAmounts;
  const available = {map, transfer, support, history, other, pay, amounts};

  ShortcutsEditorLayout editor(ShortcutSelection selection) =>
      ShortcutsEditorLayout(selection: selection, available: available);

  group('divider layout', () {
    test('post-removal indices include the fixed separator', () {
      final layout = editor(
        ShortcutSelection([map, transfer], more: [history, other]),
      );
      expect(layout.items, [
        map,
        transfer,
        null,
        history,
        other,
        pay,
        amounts,
        support,
      ]);
      final moved = layout.move(0, 1);
      expect(moved.actions, [transfer, map]);
      expect(moved.more, [history, other, pay, amounts, support]);
      final toMore = layout.move(0, 2);
      expect(toMore.actions, [transfer]);
      expect(toMore.more, [map, history, other, pay, amounts, support]);
      expect(layout.move(2, 0).actions, [map, transfer]);
      expect(layout.move(2, 0).more, [history, other]);
    });

    test(
      'inserting More at the end of full Home ejects the old third item',
      () {
        final layout = editor(
          ShortcutSelection([map, transfer, support], more: [history, other]),
        );
        final moved = layout.move(4, 3);
        expect(moved.actions, [map, transfer, history]);
        expect(moved.more, [support, other, pay, amounts]);
      },
    );

    test('moves into empty Home and preserves More ordering', () {
      final layout = editor(ShortcutSelection([], more: [other, history, pay]));
      final moved = layout.move(2, 0);
      expect(moved.actions, [history]);
      expect(moved.more, [other, pay, amounts, support, map, transfer]);
      final reordered = editor(moved).move(2, 4);
      expect(reordered.more, [pay, amounts, other, support, map, transfer]);
    });

    test('semantic moves match their drag destinations', () {
      final layout = editor(
        ShortcutSelection([map, transfer, support], more: [history, other]),
      );
      final home = layout.moveToHome(history);
      final dragHome = layout.move(
        layout.items.indexOf(history),
        layout.home.length,
      );
      expect(home.actions, dragHome.actions);
      expect(home.more, dragHome.more);
      final more = layout.moveToMore(transfer);
      final dragMore = layout.move(
        layout.items.indexOf(transfer),
        layout.home.length,
      );
      expect(more.actions, dragMore.actions);
      expect(more.more, dragMore.more);
    });

    test('a drop on a tile of the same zone takes that cell', () {
      final layout = editor(
        ShortcutSelection([map, transfer, support], more: [history, other]),
      );
      expect(layout.dropOn(map, support).actions, [transfer, support, map]);
      expect(layout.dropOn(support, map).actions, [support, map, transfer]);
      final more = layout.dropOn(history, pay);
      expect(more.actions, [map, transfer, support]);
      expect(more.more, [other, pay, history, amounts]);
      expect(layout.dropOn(map, map), same(layout.move(0, 0)));
    });

    test('a drop across zones lands before the target tile', () {
      final layout = editor(
        ShortcutSelection([map, transfer], more: [history, other]),
      );
      final toMore = layout.dropOn(map, other);
      expect(toMore.actions, [transfer]);
      expect(toMore.more, [history, map, other, pay, amounts, support]);
      final toHome = layout.dropOn(other, transfer);
      expect(toHome.actions, [map, other, transfer]);
      expect(toHome.more, [history, pay, amounts, support]);
    });

    test('a drop on a full Home ejects its last action into More', () {
      final layout = editor(
        ShortcutSelection([map, transfer, support], more: [history, other]),
      );
      final onTile = layout.dropOn(other, map);
      expect(onTile.actions, [other, map, transfer]);
      expect(onTile.more, [support, history, pay, amounts]);
      final atEnd = layout.dropAtEnd(other, onHome: true);
      expect(atEnd.actions, layout.moveToHome(other).actions);
      expect(atEnd.more, layout.moveToHome(other).more);
    });

    test('a drop at the end of a zone appends to it', () {
      final layout = editor(
        ShortcutSelection([map, transfer], more: [history, other]),
      );
      expect(layout.dropAtEnd(map, onHome: true).actions, [transfer, map]);
      expect(layout.dropAtEnd(history, onHome: true).actions, [
        map,
        transfer,
        history,
      ]);
      final toMore = layout.dropAtEnd(map, onHome: false);
      expect(toMore.actions, [transfer]);
      expect(toMore.more, [history, other, pay, amounts, support, map]);
      expect(layout.dropAtEnd(transfer, onHome: true), same(layout.move(1, 1)));
    });

    test('a full Home keeps newly pinned actions and sends dormant overflow to More', () {
      final layout = ShortcutsEditorLayout(
        selection: ShortcutSelection(
          [map, pay, transfer],
          more: [history, Shortcut.support, other],
        ),
        available: {map, transfer, history, other},
      );
      final moved = layout.move(layout.items.indexOf(history), 0);
      expect(moved.actions, [history, map, transfer]);
      expect(moved.more, [other, Shortcut.support, pay]);
      final restored = ShortcutsLayout.resolve(
        available: {map, pay, transfer, history, other},
        selection: moved,
      );
      expect(restored.primary, [history, map, transfer]);
      expect(restored.more, contains(pay));
    });

    test(
      'stored selections over three are displayed without a write',
      () async {
        final storage = FakeStorage()
          ..value = '{"home":["map","transfer","support","pay"],"more":[]}';
        final facade = createShortcutsCubit(
          storage: storage,
          warning: (_) {},
          exchangeVisible: Stream.value(true),
        );
        final selection = await facade.load();
        expect(selection, isNotNull);
        expect(selection?.actions, [map, transfer, support, pay]);
        final layout = editor(selection as ShortcutSelection);
        expect(layout.home, [map, transfer, support]);
        expect(layout.more.first, pay);
        expect(storage.writes, 0);
        expect(
          storage.value,
          '{"home":["map","transfer","support","pay"],"more":[]}',
        );
        facade.close();
      },
    );

    test('empty Home stays empty without rewriting', () async {
      final storage = FakeStorage()..value = '{"home":[],"more":[]}';
      final facade = createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
      );
      final selection = await facade.load();
      expect(
        ShortcutsLayout.resolve(
          available: available,

          selection: selection,
        ).primary,
        isEmpty,
      );
      expect(editor(selection as ShortcutSelection).home, isEmpty);
      expect(selection.actions, isEmpty);
      expect(storage.value, '{"home":[],"more":[]}');
      expect(storage.writes, 0);
      facade.close();
    });
  });

  group('public storage facade', () {
    test(
      'reads and writes the object format without rewriting on load',
      () async {
        final storage = FakeStorage()
          ..value = '{"home":["map","history"],"more":[]}';
        final facade = createShortcutsCubit(
          storage: storage,
          warning: (_) {},
          exchangeVisible: Stream.value(true),
        );
        final loaded = await facade.load();
        expect(loaded?.actions, [map, history]);
        expect(loaded?.more, isEmpty);
        expect(storage.writes, 0);
        expect(
          await facade.save(ShortcutSelection([transfer])),
          isA<Ok<void, ShortcutsFailure>>(),
        );
        expect(jsonDecode(storage.value as String), {
          'home': ['transfer'],
          'more': [],
        });
        expect(
          await facade.save(ShortcutSelection([map], more: [other, history])),
          isA<Ok<void, ShortcutsFailure>>(),
        );
        expect(jsonDecode(storage.value as String), {
          'home': ['map'],
          'more': ['exchange', 'history'],
        });
        facade.close();
        final reloadedFacade = createShortcutsCubit(
          storage: storage,
          warning: (_) {},
          exchangeVisible: Stream.value(true),
        );
        final reloaded = await reloadedFacade.load();
        expect(reloaded?.actions, [map]);
        expect(reloaded?.more, [other, history]);
        expect(storage.writes, 2);
        reloadedFacade.close();
      },
    );

    test('invalid data warns and is never rewritten', () async {
      for (final raw in [
        '{"home":["map"],"more":["map"]}',
        '{"version":1,"home":[],"more":[]}',
        '{"version":3,"home":[],"more":[]}',
        '{"home":[]}',
        '{"home":[],"more":[1]}',
        '{"home":"map","more":[]}',
      ]) {
        final warnings = <String>[];
        final storage = FakeStorage()..value = raw;
        final facade = createShortcutsCubit(
          storage: storage,
          warning: warnings.add,
          exchangeVisible: Stream.value(true),
        );
        expect(await facade.load(), isNull, reason: raw);
        expect(warnings, [
          'Could not read quick actions preference; using defaults',
        ], reason: raw);
        expect(storage.value, raw);
        expect(storage.writes, 0);
        facade.close();
      }
    });

    test('write failures are returned as typed failures', () async {
      final storage = FakeStorage()..failWrite = true;
      final facade = createShortcutsCubit(
        storage: storage,
        warning: (_) {},
        exchangeVisible: Stream.value(true),
      );
      final result = await facade.save(ShortcutSelection([map]));
      expect(result, isA<Err<void, ShortcutsFailure>>());
      expect(
        (result as Err<void, ShortcutsFailure>).failure,
        isA<ShortcutsStorageFailure>(),
      );
      expect(storage.writes, 0);
      facade.close();
    });
  });
}
