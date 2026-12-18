import 'package:shortcuts/shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';

const defaults = [
  Shortcut.history,
  Shortcut.transfer,
  Shortcut.support,
  Shortcut.toggleAmounts,
];
const walletActions = {...defaults, Shortcut.map};

void main() {
  test('OFF keeps More with amount visibility and Map', () {
    final layout = ShortcutsLayout.resolve(available: walletActions);
    expect(layout.primary, defaults.take(3));
    expect(layout.more, [Shortcut.toggleAmounts, Shortcut.map]);
  });

  test('ON prioritizes exchange then app controls then hidden favorites', () {
    final selection = ShortcutSelection([Shortcut.pay, Shortcut.map]);
    final layout = ShortcutsLayout.resolve(
      available: ShortcutsSurface.wallet.actions.toList().toSet(),

      selection: selection,
    );
    expect(layout.primary, [Shortcut.pay, Shortcut.map]);
    expect(layout.more, [
      Shortcut.exchange,
      Shortcut.toggleAmounts,
      Shortcut.support,
      Shortcut.priceHistory,
      Shortcut.transfer,
      Shortcut.history,
    ]);
    expect(selection.actions, [Shortcut.pay, Shortcut.map]);
  });

  test('empty and filtered selections keep all actions in More', () {
    for (final chosen in [
      <Shortcut>[],
      [Shortcut.pay],
    ]) {
      final selection = ShortcutSelection(chosen);
      final layout = ShortcutsLayout.resolve(
        available: walletActions,

        selection: selection,
      );
      expect(layout.primary, isEmpty);
      expect(layout.more, [
        Shortcut.toggleAmounts,
        Shortcut.support,
        Shortcut.map,
        Shortcut.transfer,
        Shortcut.history,
      ]);
      expect(selection.actions, chosen);
    }
  });

  test('Home keeps three actions and sends the fourth to More', () {
    final four = ShortcutsLayout.resolve(available: defaults.toSet());
    expect(four.primary, defaults.take(3));
    expect(four.more, [Shortcut.toggleAmounts]);
    expect(four.primary.length + 1, ShortcutsLayout.maximumCells);
    final five = ShortcutsLayout.resolve(available: walletActions);
    expect(five.primary, defaults.take(3));
    expect(five.more, [Shortcut.toggleAmounts, Shortcut.map]);
    expect(five.primary.length + 1, ShortcutsLayout.maximumCells);
  });
}
