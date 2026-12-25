import 'package:shortcuts/src/data/shortcuts_repository_impl.dart';
import 'package:shortcuts/src/domain/shortcut.dart';
import 'package:shortcuts/src/domain/shortcuts_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'shortcuts_test.dart' show MemoryStorage;

void main() {
  test('always writes the object format and rejects arrays', () async {
    final storage = MemoryStorage();
    final repository = ShortcutsRepositoryImpl(storage);
    await repository.save(ShortcutSelection([Shortcut.map]));
    expect(storage.value, '{"home":["map"],"more":[]}');
    storage.value = '["map"]';
    expect(
      await repository.load(),
      isA<Err<ShortcutSelection?, ShortcutsFailure>>(),
    );
  });

  test('persists and removes an ordered selection', () async {
    final storage = MemoryStorage();
    final repository = ShortcutsRepositoryImpl(storage);
    final selection = ShortcutSelection(
      ShortcutsSurface.wallet.actions.toList().reversed,
    );
    expect(await repository.save(selection), isA<Ok<void, ShortcutsFailure>>());
    final result = await repository.load();
    expect(result, isA<Ok<ShortcutSelection?, ShortcutsFailure>>());
    final loaded = (result as Ok<ShortcutSelection?, ShortcutsFailure>).value;
    expect(
      loaded?.actions,
      ShortcutsSurface.wallet.actions.toList().reversed.toList(),
    );
    expect(await repository.reset(), isA<Ok<void, ShortcutsFailure>>());
    expect(storage.value, isNull);
  });

  test(
    'malformed data becomes a typed failure without leaking its contents',
    () async {
      final storage = MemoryStorage()..value = 'private invalid value';
      final result = await ShortcutsRepositoryImpl(storage).load();
      expect(result, isA<Err<ShortcutSelection?, ShortcutsFailure>>());
      final failure =
          (result as Err<ShortcutSelection?, ShortcutsFailure>).failure;
      expect(failure.logMessage, 'read');
      expect(storage.value, 'private invalid value');
    },
  );
}
