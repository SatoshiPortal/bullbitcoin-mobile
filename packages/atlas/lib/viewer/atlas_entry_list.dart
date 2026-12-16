import 'package:bull_ui/bull_ui.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'atlas_format.dart';
import 'atlas_status.dart';

/// The entries of one flow, or the results of the search field.
class AtlasEntryList extends StatelessWidget {
  const AtlasEntryList({
    required this.entries,
    required this.selectedId,
    required this.onSelect,
    required this.showFlow,
    super.key,
  });

  final List<AtlasEntry> entries;
  final String? selectedId;
  final ValueChanged<AtlasEntry> onSelect;

  /// True while filtering across flows, so each row says where it lives.
  final bool showFlow;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Center(
        child: Text(
          'No entry matches this filter.',
          style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
        ),
      );
    }
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, index) => _EntryRow(
        entry: entries[index],
        selected: entries[index].id == selectedId,
        showFlow: showFlow,
        onTap: () => onSelect(entries[index]),
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.selected,
    required this.showFlow,
    required this.onTap,
  });

  final AtlasEntry entry;
  final bool selected;
  final bool showFlow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.fromLTRB(14, 5, 12, 5),
        decoration: BoxDecoration(
          color: selected ? colors.surfaceContainerHighest : colors.transparent,
          border: Border(bottom: BorderSide(color: colors.border)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: AtlasStatusBadge(status: entry.status),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.bullType.body.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    entry.pathLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.bullType.caption.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  if (showFlow) ...[
                    const SizedBox(height: 2),
                    Text(
                      '${atlasFlowLabel(entry.flow)} · ${entry.kind}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.caption.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
