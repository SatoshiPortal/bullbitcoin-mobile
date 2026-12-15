import 'package:bull_ui/bull_ui.dart';
import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_location.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'atlas_entry_list.dart';
import 'atlas_flow_rail.dart';
import 'atlas_frame_pane.dart';
import 'atlas_format.dart';
import 'atlas_location_match.dart';

/// The viewer: flows on the left, their entries in the middle, the selected
/// entry in a phone frame on the right.
///
/// It reads only the committed registry. No locator, no bootstrap and no
/// business logic: an entry without a frame says so inside the phone.
class AtlasViewer extends StatefulWidget {
  const AtlasViewer({
    required this.themeType,
    required this.onToggleTheme,
    this.initialEntryId,
    super.key,
  });

  /// Below this width, the three-column layout (208 px rail + 380 px list +
  /// phone frame) cannot keep all three panes readable, so the viewer switches
  /// to a single-pane drill-down: flows -> entries -> detail.
  static const double narrowBreakpoint = 900;

  final AppThemeType themeType;
  final VoidCallback onToggleTheme;

  /// Optional manifest entry id to select on startup.
  final String? initialEntryId;

  @override
  State<AtlasViewer> createState() => _AtlasViewerState();
}

enum _NarrowPane { flows, entries, detail }

class _AtlasViewerState extends State<AtlasViewer> {
  static final Map<String, List<AtlasEntry>> _flows = () {
    final flows = <String, List<AtlasEntry>>{};
    for (final entry in atlasEntries) {
      flows.putIfAbsent(entry.flow, () => <AtlasEntry>[]).add(entry);
    }
    return Map<String, List<AtlasEntry>>.unmodifiable(flows);
  }();

  final _search = TextEditingController();
  final _narrowBackFocusNode = FocusNode();
  final _detailPaneKey = GlobalKey();
  late String _flow;
  late String? _selectedId;
  late _NarrowPane _narrowPane;
  String? _unknownEntryId;

  /// The entry the phone is showing, which differs from [_selectedId] once the
  /// reviewer navigates inside the phone: the phone keeps its own page mounted,
  /// and the rail and the list follow what it displays.
  String? _shownId;
  var _query = '';

  @override
  void initState() {
    super.initState();
    final requested = widget.initialEntryId?.trim();
    final initial = requested == null || requested.isEmpty
        ? null
        : _entryById(requested);
    if (initial != null) {
      _flow = initial.flow;
      _selectedId = initial.id;
      _narrowPane = _NarrowPane.detail;
    } else {
      _flow = _flows.isEmpty ? '' : _flows.keys.first;
      _selectedId = atlasEntries.isEmpty ? null : atlasEntries.first.id;
      _narrowPane = _NarrowPane.flows;
      if (requested != null && requested.isNotEmpty) {
        _unknownEntryId = requested;
      }
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _narrowBackFocusNode.dispose();
    super.dispose();
  }

  AtlasEntry? get _selected => _entryById(_selectedId);

  AtlasEntry? get _shown => _entryById(_shownId ?? _selectedId);

  static AtlasEntry? _entryById(String? id) {
    if (id == null) return null;
    for (final entry in atlasEntries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  List<AtlasEntry> get _visibleEntries {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _flows[_flow] ?? const [];
    return [
      for (final entry in atlasEntries)
        if (entry.id.toLowerCase().contains(query) ||
            entry.title.toLowerCase().contains(query) ||
            (entry.path ?? '').toLowerCase().contains(query))
          entry,
    ];
  }

  void _focusNarrowBack() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _narrowBackFocusNode.context != null &&
          _narrowBackFocusNode.canRequestFocus) {
        _narrowBackFocusNode.requestFocus();
      }
    });
  }

  void _selectFlow(String flow) {
    setState(() {
      _flow = flow;
      _search.clear();
      _query = '';
      final entries = _flows[flow];
      _selectedId = entries == null || entries.isEmpty
          ? null
          : entries.first.id;
      _shownId = _selectedId;
      _narrowPane = _NarrowPane.entries;
      _unknownEntryId = null;
    });
    _focusNarrowBack();
  }

  void _selectEntry(AtlasEntry entry) {
    setState(() {
      _selectedId = entry.id;
      _shownId = entry.id;
      // Highlight the flow the entry lives in, even while a search lists every
      // flow: clearing the field then shows that flow rather than an unrelated
      // one.
      _flow = entry.flow;
      _narrowPane = _NarrowPane.detail;
      _unknownEntryId = null;
    });
    _focusNarrowBack();
  }

  void _narrowBack() {
    setState(() {
      if (_narrowPane == _NarrowPane.detail) {
        _selectedId = _shownId ?? _selectedId;
      }
      _narrowPane = switch (_narrowPane) {
        _NarrowPane.detail => _NarrowPane.entries,
        _NarrowPane.entries => _NarrowPane.flows,
        _NarrowPane.flows => _NarrowPane.flows,
      };
    });
    if (_narrowPane != _NarrowPane.flows) _focusNarrowBack();
  }

  /// Follows a navigation made inside the phone.
  ///
  /// The phone mounts the page it was opened at, so its nested router is what
  /// moves; this keeps the rail, the entry list and the pane caption on the
  /// page the reviewer is looking at. The page stays mounted, so a pushed
  /// target still pops back to the page it came from.
  void _followLocation(String location) {
    final entry = atlasEntryAt(location);
    if (entry == null || entry.id == _shown?.id) return;
    setState(() {
      _shownId = entry.id;
      _flow = entry.flow;
      if (_query.isNotEmpty) {
        // The list follows the page: a filter left from another flow would hide
        // the entry the reviewer just reached.
        _search.clear();
        _query = '';
      }
    });
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final searching = _query.trim().isNotEmpty;
    return Scaffold(
      backgroundColor: colors.background,
      body: Column(
        children: [
          _Header(
            entryCount: atlasEntries.length,
            flowCount: _flows.length,
            themeType: widget.themeType,
            onToggleTheme: widget.onToggleTheme,
          ),
          Divider(height: 1, color: colors.border),
          if (_unknownEntryId case final entryId?)
            _UnknownEntryBanner(
              entryId: entryId,
              onDismiss: () => setState(() => _unknownEntryId = null),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final flowRail = AtlasFlowRail(
                  counts: {
                    for (final MapEntry(key: flow, value: entries)
                        in _flows.entries)
                      flow: entries.length,
                  },
                  selected: _flow,
                  onSelect: _selectFlow,
                );
                final entryColumn = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                      child: TextField(
                        controller: _search,
                        onChanged: (value) => setState(() => _query = value),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Filter by id, title or path',
                          prefixIcon: const Icon(Icons.search, size: 18),
                          suffixIcon: searching
                              ? IconButton(
                                  tooltip: 'Clear filter',
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: _clearSearch,
                                )
                              : null,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              context.bullShapes.input,
                            ),
                          ),
                        ),
                        style: context.bullType.label.copyWith(
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        searching
                            ? atlasCount(
                                _visibleEntries.length,
                                'match',
                                'matches',
                              )
                            : '${atlasFlowLabel(_flow)} · '
                                  '${atlasCount(_visibleEntries.length, 'entry', 'entries')}',
                        style: context.bullType.caption.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                    Expanded(
                      child: AtlasEntryList(
                        entries: _visibleEntries,
                        selectedId: _shown?.id,
                        onSelect: _selectEntry,
                        showFlow: searching,
                      ),
                    ),
                  ],
                );
                final isNarrow =
                    constraints.maxWidth < AtlasViewer.narrowBreakpoint;
                final detailPane = AtlasPhoneLocation(
                  key: _detailPaneKey,
                  onLocation: _followLocation,
                  child: AtlasFramePane(
                    entry: _selected,
                    shown: _shown,
                    fitWidth: isNarrow,
                  ),
                );

                if (isNarrow) {
                  final entriesLabel = searching
                      ? 'Filtered results'
                      : atlasFlowLabel(_flow);
                  final title = switch (_narrowPane) {
                    _NarrowPane.flows => 'Flows',
                    _NarrowPane.entries => entriesLabel,
                    _NarrowPane.detail =>
                      _shown?.title ?? _selected?.title ?? entriesLabel,
                  };
                  final backTooltip = switch (_narrowPane) {
                    _NarrowPane.detail => 'Back to $entriesLabel',
                    _NarrowPane.entries => 'Back to flows',
                    _NarrowPane.flows => null,
                  };
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _NarrowNavBar(
                        title: title,
                        backTooltip: backTooltip,
                        backFocusNode: _narrowBackFocusNode,
                        onBack: _narrowPane == _NarrowPane.flows
                            ? null
                            : _narrowBack,
                      ),
                      Expanded(
                        child: switch (_narrowPane) {
                          _NarrowPane.flows => flowRail,
                          _NarrowPane.entries => entryColumn,
                          _NarrowPane.detail => detailPane,
                        },
                      ),
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 208, child: flowRail),
                    VerticalDivider(width: 1, color: colors.border),
                    SizedBox(width: 380, child: entryColumn),
                    VerticalDivider(width: 1, color: colors.border),
                    Expanded(child: detailPane),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.entryCount,
    required this.flowCount,
    required this.themeType,
    required this.onToggleTheme,
  });

  final int entryCount;
  final int flowCount;
  final AppThemeType themeType;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 16, 14),
      child: Row(
        children: [
          Icon(Icons.map_outlined, color: colors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'App atlas',
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${atlasCount(entryCount, 'routing-table entry', 'routing-table entries')} · '
                  '${atlasCount(flowCount, 'flow')} · '
                  'generated from packages/atlas/manifest.yaml',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.bullType.caption.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: themeType == AppThemeType.light
                ? 'Switch to the dark theme'
                : 'Switch to the light theme',
            onPressed: onToggleTheme,
            icon: Icon(
              themeType == AppThemeType.light
                  ? Icons.dark_mode_outlined
                  : Icons.light_mode_outlined,
            ),
          ),
        ],
      ),
    );
  }
}

class _NarrowNavBar extends StatelessWidget {
  const _NarrowNavBar({
    required this.title,
    this.backTooltip,
    this.backFocusNode,
    this.onBack,
  });

  final String title;
  final String? backTooltip;
  final FocusNode? backFocusNode;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              if (onBack != null)
                IconButton(
                  focusNode: backFocusNode,
                  tooltip: backTooltip ?? 'Back',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back, size: 20),
                )
              else
                const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnknownEntryBanner extends StatelessWidget {
  const _UnknownEntryBanner({required this.entryId, required this.onDismiss});

  final String entryId;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 16, color: colors.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Unknown entry "$entryId" — showing the default entry.',
                style: context.bullType.caption.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              onPressed: onDismiss,
              icon: Icon(Icons.close, color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
