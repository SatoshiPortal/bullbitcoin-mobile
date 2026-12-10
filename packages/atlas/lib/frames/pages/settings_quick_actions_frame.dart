import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

class SettingsQuickActionsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsQuickActionsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const SettingsQuickActionsFixture(exchange: false),
  );
}

class SettingsQuickActionsFixture extends StatefulWidget {
  final bool exchange;

  const SettingsQuickActionsFixture({required this.exchange, super.key});

  @override
  State<SettingsQuickActionsFixture> createState() =>
      _SettingsQuickActionsFixtureState();
}

class _SettingsQuickActionsFixtureState
    extends State<SettingsQuickActionsFixture> {
  static const _wallet = <(String, IconData)>[
    ('Pay', Icons.send),
    ('Swap', Icons.swap_horiz),
    ('Map', Icons.map_outlined),
    ('History', Icons.history),
    ('Price', Icons.show_chart),
    ('Support', Icons.support_agent),
  ];
  static const _exchange = <(String, IconData)>[
    ('Buy', Icons.add_circle_outline),
    ('Sell', Icons.currency_exchange),
    ('Pay', Icons.send),
    ('History', Icons.history),
    ('Support', Icons.support_agent),
  ];
  late List<(String, IconData)> home = _actions.take(3).toList();
  List<(String, IconData)> get _actions =>
      widget.exchange ? _exchange : _wallet;

  void _move((String, IconData) action, {required bool toPrimary}) {
    setState(() {
      home.remove(action);
      if (toPrimary) {
        if (home.length == 3) home.removeLast();
        home.add(action);
      }
    });
  }

  Widget _zone(Widget child, {required bool toPrimary}) =>
      DragTarget<(String, IconData)>(
        builder: (_, _, _) => child,
        onAcceptWithDetails: (details) =>
            _move(details.data, toPrimary: toPrimary),
      );

  Widget _tile(
    (String, IconData) action,
    double size, {
    required bool primary,
  }) {
    final (label, icon) = action;
    final face = _face(label, icon);
    return Semantics(
      label: label,
      customSemanticsActions: {
        CustomSemanticsAction(
          label: primary
              ? 'Move to More'
              : (widget.exchange ? 'Move to Exchange' : 'Move to Home'),
        ): () =>
            _move(action, toPrimary: !primary),
      },
      child: ExcludeSemantics(
        child: LongPressDraggable<(String, IconData)>(
          data: action,
          feedback: SizedBox(width: size, child: face),
          childWhenDragging: Opacity(opacity: 0.3, child: face),
          child: face,
        ),
      ),
    );
  }

  Widget _face(String label, IconData icon, {bool outlined = false}) =>
      AbsorbPointer(
        child: BullQuickAction(
          label: label,
          icon: icon,
          onPressed: () {},
          outlined: outlined,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final surface = widget.exchange ? 'Exchange' : 'Home';
    return QuickActionsSettingsView(
      title: 'Quick actions',
      loadingLabel: 'Loading',
      savingLabel: 'Saving…',
      resetLabel: 'Restore defaults',
      saving: false,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      onReset: () => setState(() => home = _actions.take(3).toList()),
      editor: QuickActionsEditorView(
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
              _tile(home[i], cell, primary: true)
            else
              Container(
                height: BullQuickAction.height,
                decoration: BoxDecoration(
                  border: Border.all(color: context.bull.border),
                  borderRadius: BorderRadius.circular(
                    context.bullShapes.button,
                  ),
                ),
              ),
          _face('More', BullIcons.moreHoriz, outlined: true),
        ],
        more: (_, cell) => [
          for (final action in _actions)
            if (!home.contains(action)) _tile(action, cell, primary: false),
        ],
        primaryZone: (child) => _zone(child, toPrimary: true),
        moreZone: (child) => _zone(child, toPrimary: false),
      ),
    );
  }
}
