import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart' show BullIcons;
import 'package:material_ui/material_ui.dart';
import 'package:settings_pages/settings_pages.dart' show showShortcutsRestored;
import 'package:shortcuts_pages/shortcuts_pages.dart';

abstract final class ShortcutsFrameState {
  static const labels = {'default': 'Defaults'};
  static const _home = [
    'history',
    'transfer',
    'support',
    'more',
    'pay',
    'exchange',
    'toggleAmounts',
    'map',
  ];
  static const _exchange = [
    'buy',
    'sell',
    'pay',
    'more',
    'transfer',
    'history',
    'support',
  ];

  static bool accepts(String id, {required bool exchange}) {
    final defaults = exchange ? _exchange : _home;
    final items = id.split('|');
    return items.length == defaults.length &&
        items.toSet().containsAll(defaults) &&
        items.indexOf('more') <= 3;
  }

  static List<String> read(String id, {required bool exchange}) =>
      accepts(id, exchange: exchange)
      ? id.split('|')
      : exchange
      ? _exchange
      : _home;
}

class SettingsShortcutsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsShortcutsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const SettingsShortcutsFixture(exchange: false),
  );
}

class SettingsShortcutsFixture extends StatelessWidget {
  final bool exchange;

  const SettingsShortcutsFixture({required this.exchange, super.key});

  String get _entryId =>
      exchange ? 'settings-exchange-shortcuts' : 'settings-shortcuts';

  @override
  Widget build(BuildContext context) {
    final copy = ShortcutsLocalizations.of(context);
    final current = AtlasFixtureVariants.of(context, _entryId);
    final order = ShortcutsFrameState.read(current, exchange: exchange);
    final home = order.takeWhile((item) => item != 'more').toList();
    final more = order.skipWhile((item) => item != 'more').skip(1).toList();

    void select(List<String> next) =>
        AtlasFixtureVariants.select(context, _entryId, next.join('|'));
    void move(String action, String target, {required bool after}) {
      if (action == target) return;
      final next = [
        for (final item in order)
          if (item != action) ...[
            if (item == target && !after) action,
            item,
            if (item == target && after) action,
          ],
      ];
      if (next.indexOf('more') > 3) {
        final displaced = home.last;
        next.remove(displaced);
        final firstUnpinned = next
            .skipWhile((item) => item != 'more')
            .skip(1)
            .firstOrNull;
        if (firstUnpinned == null) {
          next.add(displaced);
        } else {
          next.insert(next.indexOf(firstUnpinned), displaced);
        }
      }
      select(next);
    }

    void restore() {
      final defaults = ShortcutsFrameState.read('default', exchange: exchange);
      select(defaults);
      showShortcutsRestored(
        Overlay.of(context, rootOverlay: true),
        message: copy.defaultsRestored,
        undoLabel: copy.undo,
        onUndo: () {
          if (!context.mounted) return;
          if (AtlasFixtureVariants.latest(context, _entryId) ==
              defaults.join('|')) {
            select(order);
          }
        },
      );
    }

    Widget tile(String id, double width) {
      final (label, fullLabel, icon) = switch (id) {
        'pay' => (copy.pay, copy.pay, BullIcons.receiptLong),
        'exchange' => (
          copy.quickActionTrade,
          copy.quickActionTrade,
          BullIcons.candlestickChart,
        ),
        'toggleAmounts' => (
          copy.hide,
          copy.hideAmounts,
          BullIcons.currencyBitcoin,
        ),
        'support' => (copy.support, copy.supportFull, BullIcons.supportAgent),
        'map' => (copy.map, copy.map, BullIcons.map),
        'transfer' => (copy.transfer, copy.transfer, BullIcons.swapHoriz),
        'history' => (copy.history, copy.history, BullIcons.history),
        'buy' => (copy.buy, copy.buy, BullIcons.currencyBitcoin),
        'sell' => (copy.sell, copy.sell, BullIcons.paymentsOutlined),
        _ => throw StateError('Unknown shortcut $id'),
      };
      final primary = home.contains(id);
      final previous = order.takeWhile((item) => item != id).lastOrNull;
      final next = order.skipWhile((item) => item != id).skip(1).firstOrNull;
      return ShortcutsEditorTile<String>(
        action: id,
        id: id,
        label: label,
        fullLabel: fullLabel,
        icon: icon,
        width: width,
        enabled: true,
        actions: {
          if (previous != null)
            copy.moveUp: () => move(id, previous, after: false),
          if (next != null) copy.moveDown: () => move(id, next, after: true),
          if (primary)
            copy.moveToMore: () => move(id, 'more', after: true)
          else
            (exchange ? copy.moveToExchange : copy.moveToHome): () =>
                move(id, 'more', after: false),
        },
        onDrop: (source) => move(
          source,
          id,
          after:
              order.indexOf(source) < order.indexOf(id) &&
              primary == home.contains(source),
        ),
      );
    }

    return ShortcutsSettingsPage(
      saving: false,
      onClose: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      onReset: restore,
      editor: ShortcutsEditor(
        hint: exchange ? copy.dragHintExchange : copy.dragHint,
        primaryTitle: exchange ? copy.onExchange : copy.onHome,
        moreTitle: copy.inMore,
        emptyHint: home.isEmpty ? copy.emptyHint : null,
        primarySlots: 3,
        primary: (_, cell) => [
          for (final index in const [0, 1, 2])
            if (index < home.length)
              tile(home[index], cell)
            else
              const ShortcutsEditorEmptySlot(),
          ShortcutsEditorMoreTile<String>(
            label: copy.more,
            enabled: true,
            onDrop: (action) => move(action, 'more', after: true),
          ),
        ],
        more: (_, cell) => [for (final item in more) tile(item, cell)],
        primaryZone: (child) => ShortcutsDropZone<String>(
          enabled: true,
          child: child,
          onDrop: (action) => move(action, 'more', after: false),
        ),
        moreZone: (child) => ShortcutsDropZone<String>(
          enabled: true,
          child: child,
          onDrop: (action) => move(action, order.last, after: true),
        ),
      ),
    );
  }
}
