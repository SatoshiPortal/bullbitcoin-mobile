/// The closed catalogue with stable persisted identifiers.
enum QuickAction {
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

  const QuickAction(this.id);
  final String id;
}

/// A custom ordered selection of distinct actions.
final class QuickActionSelection {
  QuickActionSelection(
    Iterable<QuickAction> actions, {
    Iterable<QuickAction> more = const [],
  }) : actions = List.unmodifiable(actions),
       more = List.unmodifiable(more) {
    final combined = [...this.actions, ...this.more];
    if (combined.toSet().length != combined.length) {
      throw ArgumentError('A selection must contain distinct actions');
    }
  }

  final List<QuickAction> actions;
  final List<QuickAction> more;
}

/// The visible selection and its canonical complement.
final class QuickActionsLayout {
  QuickActionsLayout._(this.primary, this.more);

  static const defaults = [
    QuickAction.history,
    QuickAction.transfer,
    QuickAction.support,
  ];

  /// The Home row on iOS, where the exchange stays hidden.
  static const iosDefaults = defaults;

  static const int maximumCells = 4;
  static const int maximumHomeActions = 3;

  static const moreOrder = [
    QuickAction.pay,
    QuickAction.exchange,
    QuickAction.toggleAmounts,
    QuickAction.support,
    QuickAction.priceHistory,
    QuickAction.map,
    QuickAction.transfer,
    QuickAction.history,
  ];

  final List<QuickAction> primary;
  final List<QuickAction> more;

  factory QuickActionsLayout.resolve({
    required Set<QuickAction> available,
    QuickActionSelection? selection,
    List<QuickAction> defaults = QuickActionsLayout.defaults,
    List<QuickAction> moreOrder = QuickActionsLayout.moreOrder,
  }) {
    final requested = selection?.actions ?? defaults;
    final selected = <QuickAction>[];
    for (final action in requested) {
      if (available.contains(action) && selected.contains(action) == false) {
        selected.add(action);
      }
    }
    final primary = selected.take(maximumHomeActions).toList();
    return QuickActionsLayout._(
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

/// A screen with its own quick action row: which actions it offers, its
/// defaults, the order of its More sheet and where its choice is saved.
enum QuickActionsSurface {
  /// Wallet Home.
  wallet(
    storageKey: 'quick_actions',
    actions: {
      QuickAction.map,
      QuickAction.transfer,
      QuickAction.history,
      QuickAction.pay,
      QuickAction.exchange,
      QuickAction.support,
      QuickAction.priceHistory,
      QuickAction.toggleAmounts,
    },
    defaults: QuickActionsLayout.defaults,
    moreOrder: QuickActionsLayout.moreOrder,
  ),

  /// The Exchange home: trading first, the rest in More.
  exchange(
    storageKey: 'exchange_quick_actions',
    actions: {
      QuickAction.buy,
      QuickAction.sell,
      QuickAction.pay,
      QuickAction.transfer,
      QuickAction.history,
      QuickAction.support,
      QuickAction.priceHistory,
    },
    defaults: [QuickAction.buy, QuickAction.sell, QuickAction.pay],
    moreOrder: [
      QuickAction.transfer,
      QuickAction.history,
      QuickAction.support,
      QuickAction.priceHistory,
      QuickAction.buy,
      QuickAction.sell,
      QuickAction.pay,
    ],
  );

  const QuickActionsSurface({
    required this.storageKey,
    required this.actions,
    required this.defaults,
    required this.moreOrder,
  });

  final String storageKey;
  final Set<QuickAction> actions;
  final List<QuickAction> defaults;
  final List<QuickAction> moreOrder;
}
