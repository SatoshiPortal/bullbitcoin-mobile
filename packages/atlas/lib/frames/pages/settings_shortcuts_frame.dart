import 'package:bull_ui/bull_ui.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:settings_pages/settings_pages.dart' show showShortcutsRestored;

import 'package:shortcuts_pages/shortcuts_pages.dart'
    show
        ShortcutsDropZone,
        ShortcutsEditor,
        ShortcutsEditorEmptySlot,
        ShortcutsEditorMoreTile,
        ShortcutsEditorTile,
        ShortcutsSettingsPage;

class SettingsShortcutsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsShortcutsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const SettingsShortcutsFixture(exchange: false),
  );
}

class SettingsShortcutsFixture extends StatefulWidget {
  final bool exchange;

  const SettingsShortcutsFixture({required this.exchange, super.key});

  @override
  State<SettingsShortcutsFixture> createState() =>
      _SettingsShortcutsFixtureState();
}

class _SettingsShortcutsFixtureState extends State<SettingsShortcutsFixture> {
  static const _catalogue = <String, (String, String, IconData)>{
    'pay': ('Pay', 'Pay', BullIcons.receiptLong),
    'exchange': ('Exchange', 'Exchange', BullIcons.candlestickChart),
    'toggleAmounts': ('Hide', 'Hide amounts', BullIcons.currencyBitcoin),
    'support': ('Support', 'Support', BullIcons.supportAgent),
    'map': ('Map', 'Map', BullIcons.map),
    'transfer': ('Swap', 'Swap', BullIcons.swapHoriz),
    'history': ('History', 'History', BullIcons.history),
    'buy': ('Buy', 'Buy', BullIcons.currencyBitcoin),
    'sell': ('Sell', 'Sell', BullIcons.paymentsOutlined),
  };
  List<String> get _defaults => widget.exchange
      ? const ['buy', 'sell', 'pay']
      : const ['history', 'transfer', 'support'];
  List<String> get _moreOrder => widget.exchange
      ? const ['transfer', 'history', 'support', 'buy', 'sell', 'pay']
      : const [
          'pay',
          'exchange',
          'toggleAmounts',
          'support',
          'map',
          'transfer',
          'history',
        ];

  late List<String> home = _defaults;
  late List<String> more = _moreOrder
      .where((item) => !home.contains(item))
      .toList();
  var _revision = 0;

  void _restore(BuildContext context) {
    final overlay = Overlay.of(context, rootOverlay: true);
    final previousHome = home;
    final previousMore = more;
    final revision = ++_revision;
    setState(() {
      home = _defaults;
      more = _moreOrder.where((item) => !home.contains(item)).toList();
    });
    showShortcutsRestored(
      overlay,
      message: 'Default actions restored.',
      undoLabel: 'Undo',
      onUndo: () {
        if (!mounted || _revision != revision) return;
        setState(() {
          home = previousHome;
          more = previousMore;
          _revision++;
        });
      },
    );
  }

  List<String?> get _ordered => [...home, null, ...more];

  void _move(int from, int to) {
    if (from == to) return;
    final order = _ordered;
    final action = order.removeAt(from);
    order.insert(to, action);
    final boundary = order.indexOf(null);
    final nextHome = order.take(boundary).whereType<String>().toList();
    final nextMore = order.skip(boundary + 1).whereType<String>().toList();
    if (nextHome.length > 3) {
      final displaced = home.last;
      nextHome.remove(displaced);
      nextMore.insert(0, displaced);
    }
    setState(() {
      home = nextHome;
      more = nextMore;
      _revision++;
    });
  }

  Widget _zone(Widget child, {required bool toPrimary}) =>
      ShortcutsDropZone<String>(
        enabled: true,
        child: child,
        onDrop: (action) => _move(
          _ordered.indexOf(action),
          toPrimary
              ? home.length - (home.contains(action) ? 1 : 0)
              : _ordered.length - 1,
        ),
      );

  Widget _tile(String action, double size) {
    final data = _catalogue[action];
    if (data == null) throw StateError('Unknown demo action: $action');
    final (label, fullLabel, icon) = data;
    final index = _ordered.indexOf(action);
    final primary = home.contains(action);
    return ShortcutsEditorTile<String>(
      action: action,
      id: action,
      label: label,
      fullLabel: fullLabel,
      icon: icon,
      width: size,
      enabled: true,
      actions: {
        if (index > 0) 'Move up': () => _move(index, index - 1),
        if (index < _ordered.length - 1)
          'Move down': () => _move(index, index + 1),
        if (primary) 'Move to More': () => _move(index, home.length),
        if (!primary)
          (widget.exchange ? 'Move to Exchange' : 'Move to Home'): () =>
              _move(index, home.length),
      },
      onDrop: (source) {
        final from = _ordered.indexOf(source);
        if (from < 0 || from == index) return;
        final sameZone = home.contains(source) == primary;
        _move(from, sameZone || from > index ? index : index - 1);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final surface = widget.exchange ? 'Exchange' : 'Home';
    return ShortcutsSettingsPage(
      title: 'Shortcuts',
      loadingLabel: 'Loading',
      savingLabel: 'Saving…',
      resetLabel: 'Restore defaults',
      saving: false,
      onClose: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      onReset: () => _restore(context),
      editor: ShortcutsEditor(
        hint:
            'Touch and hold an action to move it. $surface holds up to 3 actions.',
        primaryTitle: 'On $surface',
        moreTitle: 'In More',
        emptyHint: home.isEmpty
            ? 'No actions selected. All actions are in More.'
            : null,
        primarySlots: 3,
        primary: (context, cell) => [
          for (var i = 0; i < 3; i++)
            if (i < home.length)
              _tile(home[i], cell)
            else
              const ShortcutsEditorEmptySlot(),
          ShortcutsEditorMoreTile<String>(
            label: 'More',
            enabled: true,
            onDrop: (action) {
              if (home.contains(action)) {
                _move(_ordered.indexOf(action), home.length);
              }
            },
          ),
        ],
        more: (_, cell) => [for (final action in more) _tile(action, cell)],
        primaryZone: (child) => _zone(child, toPrimary: true),
        moreZone: (child) => _zone(child, toPrimary: false),
      ),
    );
  }
}
