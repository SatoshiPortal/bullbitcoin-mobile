import 'package:shortcuts/src/data/shortcuts_repository_impl.dart';
import 'package:shortcuts/src/domain/shortcut.dart';
import 'package:shortcuts/src/domain/shortcuts_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'exchange_prompt_cubit_test.dart' show KeyedStorage;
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
    expect(loaded?.actions, hasLength(8));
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

  test('exchange prompt is undismissed until dismissed', () async {
    final storage = KeyedStorage();
    final repository = ShortcutsRepositoryImpl(storage);
    final before = await repository.exchangePromptDismissed();
    expect(before, isA<Ok<bool, ShortcutsFailure>>());
    expect((before as Ok<bool, ShortcutsFailure>).value, isFalse);
    expect(
      await repository.dismissExchangePrompt(),
      isA<Ok<void, ShortcutsFailure>>(),
    );
    expect(storage.values.keys, [ShortcutsRepositoryImpl.exchangePromptKey]);
    expect(
      ShortcutsRepositoryImpl.exchangePromptKey,
      'quick_actions_exchange_prompt_dismissed',
    );
    final after = await repository.exchangePromptDismissed();
    expect(after, isA<Ok<bool, ShortcutsFailure>>());
    expect((after as Ok<bool, ShortcutsFailure>).value, isTrue);
  });

  test('exchange prompt dismissal is independent of the selection', () async {
    final storage = KeyedStorage();
    final repository = ShortcutsRepositoryImpl(storage);
    await repository.save(ShortcutSelection([Shortcut.map]));
    final undismissed = await repository.exchangePromptDismissed();
    expect((undismissed as Ok<bool, ShortcutsFailure>).value, isFalse);
    await repository.dismissExchangePrompt();
    await repository.reset();
    final dismissed = await repository.exchangePromptDismissed();
    expect((dismissed as Ok<bool, ShortcutsFailure>).value, isTrue);
  });

  test('exchange prompt storage exceptions become typed failures', () async {
    final repository = ShortcutsRepositoryImpl(
      KeyedStorage()
        ..failRead = true
        ..failWrite = true,
    );
    final read = await repository.exchangePromptDismissed();
    expect(read, isA<Err<bool, ShortcutsFailure>>());
    expect(
      (read as Err<bool, ShortcutsFailure>).failure,
      isA<ShortcutsStorageFailure>(),
    );
    final write = await repository.dismissExchangePrompt();
    expect(write, isA<Err<void, ShortcutsFailure>>());
    expect(
      (write as Err<void, ShortcutsFailure>).failure,
      isA<ShortcutsStorageFailure>(),
    );
  });
}
