/// The closed catalogue with stable persisted identifiers.
enum Shortcut {
  map('map'),
  transfer('transfer'),
  history('history'),
  pay('pay'),
  exchange('exchange'),
  toggleAmounts('toggleAmounts');

  const Shortcut(this.id);
  final String id;
}

/// A custom ordered selection of distinct actions.
final class ShortcutSelection {
  ShortcutSelection(
    Iterable<Shortcut> actions, {
    Iterable<Shortcut> more = const [],
  }) : actions = List.unmodifiable(actions),
       more = List.unmodifiable(more) {
    final combined = [...this.actions, ...this.more];
    if (combined.toSet().length != combined.length) {
      throw ArgumentError('A selection must contain distinct actions');
    }
  }

  final List<Shortcut> actions;
  final List<Shortcut> more;
}

/// The visible selection and its canonical complement.
final class ShortcutsLayout {
  ShortcutsLayout._(this.primary, this.more);

  static const defaults = [
    Shortcut.history,
    Shortcut.transfer,
    Shortcut.exchange,
  ];

  /// The Home row on iOS, where the exchange stays hidden.
  static const iosDefaults = defaults;

  static const int maximumCells = 4;
  static const int maximumHomeActions = 3;

  static const moreOrder = [
    Shortcut.pay,
    Shortcut.exchange,
    Shortcut.toggleAmounts,
    Shortcut.map,
    Shortcut.transfer,
    Shortcut.history,
  ];

  final List<Shortcut> primary;
  final List<Shortcut> more;

  factory ShortcutsLayout.resolve({
    required Set<Shortcut> available,
    ShortcutSelection? selection,
    List<Shortcut> defaults = ShortcutsLayout.defaults,
  }) {
    final requested = selection?.actions ?? defaults;
    final selected = <Shortcut>[];
    for (final action in requested) {
      if (available.contains(action) && selected.contains(action) == false) {
        selected.add(action);
      }
    }
    final primary = selected.take(maximumHomeActions).toList();
    return ShortcutsLayout._(
      List.unmodifiable(primary),
      List.unmodifiable(
        {...?selection?.more, ...moreOrder}.where(
          (action) =>
              available.contains(action) && primary.contains(action) == false,
        ),
      ),
    );
  }
}
