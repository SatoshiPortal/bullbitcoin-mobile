import 'package:flutter_test/flutter_test.dart';
import 'package:shortcuts/shortcuts.dart';

void main() {
  test(
    'successive edits preserve a hidden trailing pin without losing a new pin',
    () {
      const visible = {Shortcut.history, Shortcut.support, Shortcut.map};
      final first = ShortcutsEditorLayout(
        selection: ShortcutSelection([
          Shortcut.history,
          Shortcut.support,
          Shortcut.exchange,
        ]),
        available: visible,
      ).moveToMore(Shortcut.support);
      final second = ShortcutsEditorLayout(
        selection: first,
        available: visible,
      ).moveToHome(Shortcut.map);

      // New visible pins fill the space before trailing dormant pins. All
      // three belong on Home when Exchange is visible again.
      final restored = ShortcutsLayout.resolve(
        available: {...visible, Shortcut.exchange},
        selection: second,
      );
      expect(restored.primary, [
        Shortcut.history,
        Shortcut.map,
        Shortcut.exchange,
      ]);
      expect(restored.more, contains(Shortcut.support));

      // Once all three slots are explicitly filled, the dormant pin is
      // still in More and does not replace one of the new visible pins.
      final full = ShortcutsEditorLayout(
        selection: second,
        available: {...visible, Shortcut.transfer},
      ).moveToHome(Shortcut.transfer);
      final overflow = ShortcutsLayout.resolve(
        available: {...visible, Shortcut.transfer, Shortcut.exchange},
        selection: full,
      );
      expect(overflow.primary, [
        Shortcut.history,
        Shortcut.map,
        Shortcut.transfer,
      ]);
      expect(overflow.more, containsAll([Shortcut.support, Shortcut.exchange]));
    },
  );
}
