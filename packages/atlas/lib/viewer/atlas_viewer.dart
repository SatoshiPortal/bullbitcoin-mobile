import 'package:bull_ui/bull_ui.dart';
import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'atlas_entry_list.dart';
import 'atlas_flow_rail.dart';
import 'atlas_frame_pane.dart';
import 'atlas_format.dart';

/// The viewer: flows on the left, their entries in the middle, the selected
/// entry in a phone frame on the right.
///
/// It reads only the committed registry. No locator, no bootstrap and no
/// business logic: an entry without a frame says so inside the phone.
class AtlasViewer extends StatefulWidget {
  const AtlasViewer({
    required this.themeType,
    required this.onToggleTheme,
    super.key,
  });

  final AppThemeType themeType;
  final VoidCallback onToggleTheme;

  @override
  State<AtlasViewer> createState() => _AtlasViewerState();
}

class _AtlasViewerState extends State<AtlasViewer> {
  static final Map<String, List<AtlasEntry>> _flows = () {
    final flows = <String, List<AtlasEntry>>{};
    for (final entry in atlasEntries) {
      flows.putIfAbsent(entry.flow, () => <AtlasEntry>[]).add(entry);
    }
    return Map<String, List<AtlasEntry>>.unmodifiable(flows);
  }();

  final _search = TextEditingController();
  late String _flow = _flows.isEmpty ? '' : _flows.keys.first;
  late String? _selectedId = atlasEntries.isEmpty
      ? null
      : atlasEntries.first.id;
  var _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  AtlasEntry? get _selected {
    final id = _selectedId;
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

  void _selectFlow(String flow) {
    setState(() {
      _flow = flow;
      _search.clear();
      _query = '';
      final entries = _flows[flow];
      _selectedId = entries == null || entries.isEmpty
          ? null
          : entries.first.id;
    });
  }

  void _selectEntry(AtlasEntry entry) => setState(() => _selectedId = entry.id);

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
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 208,
                  child: AtlasFlowRail(
                    counts: {
                      for (final MapEntry(key: flow, value: entries)
                          in _flows.entries)
                        flow: entries.length,
                    },
                    selected: _flow,
                    onSelect: _selectFlow,
                  ),
                ),
                VerticalDivider(width: 1, color: colors.border),
                SizedBox(
                  width: 380,
                  child: Column(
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
                              ? '${_visibleEntries.length} matches'
                              : '${atlasFlowLabel(_flow)} · '
                                    '${_visibleEntries.length} entries',
                          style: context.bullType.caption.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                      Expanded(
                        child: AtlasEntryList(
                          entries: _visibleEntries,
                          selectedId: _selectedId,
                          onSelect: _selectEntry,
                          showFlow: searching,
                        ),
                      ),
                    ],
                  ),
                ),
                VerticalDivider(width: 1, color: colors.border),
                Expanded(child: AtlasFramePane(entry: _selected)),
              ],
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
                  '$entryCount routing-table entries · $flowCount flows · '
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
