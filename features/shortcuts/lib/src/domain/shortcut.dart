/// The closed catalogue with stable persisted identifiers.
enum Shortcut {
  map('map'),
  transfer('transfer'),
  history('history'),
  pay('pay'),
  exchange('exchange'),
  support('support'),
  priceHistory('priceHistory'),
  toggleAmounts('toggleAmounts'),
  buy('buy'),
  sell('sell');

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
    Shortcut.support,
  ];

  /// The Home row on iOS, where the exchange stays hidden.
  static const iosDefaults = defaults;

  static const int maximumCells = 4;
  static const int maximumHomeActions = 3;

  static const moreOrder = [
    Shortcut.pay,
    Shortcut.exchange,
    Shortcut.toggleAmounts,
    Shortcut.support,
    Shortcut.priceHistory,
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
    List<Shortcut> moreOrder = ShortcutsLayout.moreOrder,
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

/// A screen with its own shortcuts row: which actions it offers, its
/// defaults, the order of its More sheet and where its choice is saved.
enum ShortcutsSurface {
  /// Wallet Home.
  wallet(
    storageKey: 'quick_actions',
    actions: {
      Shortcut.map,
      Shortcut.transfer,
      Shortcut.history,
      Shortcut.pay,
      Shortcut.exchange,
      Shortcut.support,
      Shortcut.priceHistory,
      Shortcut.toggleAmounts,
    },
    defaults: ShortcutsLayout.defaults,
    moreOrder: ShortcutsLayout.moreOrder,
  ),

  /// The Exchange home: trading first, the rest in More.
  exchange(
    storageKey: 'exchange_quick_actions',
    actions: {
      Shortcut.buy,
      Shortcut.sell,
      Shortcut.pay,
      Shortcut.transfer,
      Shortcut.history,
      Shortcut.support,
      Shortcut.priceHistory,
    },
    defaults: [Shortcut.buy, Shortcut.sell, Shortcut.pay],
    moreOrder: [
      Shortcut.transfer,
      Shortcut.history,
      Shortcut.support,
      Shortcut.priceHistory,
      Shortcut.buy,
      Shortcut.sell,
      Shortcut.pay,
    ],
  );

  const ShortcutsSurface({
    required this.storageKey,
    required this.actions,
    required this.defaults,
    required this.moreOrder,
  });

  final String storageKey;
  final Set<Shortcut> actions;
  final List<Shortcut> defaults;
  final List<Shortcut> moreOrder;
}
