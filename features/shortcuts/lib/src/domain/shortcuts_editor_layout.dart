import 'shortcut.dart';

/// Editable partitions; unlike Home's preview, these never inject Settings.
final class ShortcutsEditorLayout {
  ShortcutsEditorLayout({
    required ShortcutSelection selection,
    required Set<Shortcut> available,
    List<Shortcut> moreOrder = ShortcutsLayout.moreOrder,
  }) : _selection = selection,
       _available = Set.unmodifiable(available),
       home = List.unmodifiable(
         selection.actions
             .where(available.contains)
             .take(ShortcutsLayout.maximumHomeActions),
       ) {
    more = List.unmodifiable(
      {
        ...selection.more,
        ...moreOrder,
      }.where((action) => available.contains(action) && !home.contains(action)),
    );
  }

  final ShortcutSelection _selection;
  final Set<Shortcut> _available;
  final List<Shortcut> home;
  late final List<Shortcut> more;

  /// Null is the fixed, non-draggable separator. Indices include it.
  List<Shortcut?> get items => [...home, null, ...more];

  /// Flutter's onReorderItem already supplies a post-removal destination.
  ShortcutSelection move(int from, int to) {
    final ordered = items;
    if (from < 0 ||
        from >= ordered.length ||
        to < 0 ||
        to >= ordered.length ||
        from == to ||
        ordered[from] == null) {
      return _selection;
    }
    final action = ordered.removeAt(from);
    ordered.insert(to, action);
    final boundary = ordered.indexOf(null);
    final nextHome = ordered.take(boundary).whereType<Shortcut>().toList();
    final nextMore = ordered.skip(boundary + 1).whereType<Shortcut>().toList();
    if (nextHome.length > ShortcutsLayout.maximumHomeActions) {
      // Eject the previous last Home item, never the newly inserted action.
      final displaced = home.last;
      nextHome.remove(displaced);
      nextMore.insert(0, displaced);
    }
    final pins = _replaceAvailable(
      _selection.actions,
      nextHome,
      fillBeforeTrailingPins: true,
    );
    final savedMore = _replaceAvailable(_selection.more, nextMore);
    // Only an explicit promotion claims a slot ahead of dormant pins.
    // Other edits keep dormant pins in their existing partitions.
    if (action == null || home.contains(action) || !nextHome.contains(action)) {
      return ShortcutSelection(pins, more: savedMore);
    }
    final savedHome = <Shortcut>[];
    final dormantOverflow = <Shortcut>[];
    var freeSlots = ShortcutsLayout.maximumHomeActions - nextHome.length;
    for (final pin in pins) {
      if (_available.contains(pin)) {
        savedHome.add(pin);
      } else if (freeSlots > 0) {
        savedHome.add(pin);
        freeSlots--;
      } else {
        // A hidden pin cannot displace an action edited into a visible slot.
        dormantOverflow.add(pin);
      }
    }
    return ShortcutSelection(
      savedHome,
      more: [...savedMore, ...dormantOverflow],
    );
  }

  ShortcutSelection moveToHome(Shortcut action) => home.contains(action)
      ? _selection
      : move(items.indexOf(action), home.length);

  ShortcutSelection moveToMore(Shortcut action) => more.contains(action)
      ? _selection
      : move(items.indexOf(action), home.length);

  /// Drops [action] on [target]'s cell: within a zone it takes that cell,
  /// across zones it lands before [target]. A full Home ejects its last action.
  ShortcutSelection dropOn(Shortcut action, Shortcut target) {
    final ordered = items;
    final from = ordered.indexOf(action);
    final to = ordered.indexOf(target);
    if (from < 0 || to < 0 || from == to) return _selection;
    final sameZone = home.contains(action) == home.contains(target);
    return move(from, sameZone || from > to ? to : to - 1);
  }

  /// Drops [action] after the last action of Home or of More.
  ShortcutSelection dropAtEnd(Shortcut action, {required bool onHome}) {
    final from = items.indexOf(action);
    if (from < 0) return _selection;
    if (!onHome) return move(from, items.length - 1);
    return move(from, home.contains(action) ? home.length - 1 : home.length);
  }

  List<Shortcut> _replaceAvailable(
    List<Shortcut> original,
    List<Shortcut> replacement, {
    bool fillBeforeTrailingPins = false,
  }) {
    final result = <Shortcut>[];
    var index = 0;
    final lastVisible = original.lastIndexWhere(_available.contains);
    for (final (slot, action) in original.indexed) {
      if (fillBeforeTrailingPins &&
          lastVisible >= 0 &&
          slot == lastVisible + 1) {
        // Fill new visible slots before a trailing dormant pin.
        result.addAll(replacement.skip(index));
        index = replacement.length;
      }
      if (!_available.contains(action)) {
        result.add(action);
      } else if (index < replacement.length) {
        result.add(replacement[index++]);
      }
    }
    return [...result, ...replacement.skip(index)];
  }
}
