import 'package:bull_ui/bull_ui.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_frames.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'atlas_entry_cards.dart';
import 'atlas_phone_frame.dart';
import 'atlas_status.dart';

/// The right pane: the selected entry inside a phone frame.
class AtlasFramePane extends StatelessWidget {
  const AtlasFramePane({required this.entry, super.key});

  final AtlasEntry? entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final entry = this.entry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry?.title ?? 'No entry selected',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      entry?.pathLabel ?? 'Pick an entry in the list.',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.caption.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (entry != null) ...[
                if (atlasFrames.containsKey(entry.id))
                  const _FrameBadge(label: 'real frame'),
                const SizedBox(width: 12),
                AtlasStatusBadge(status: entry.status, compact: false),
              ],
            ],
          ),
        ),
        Expanded(
          child: entry == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: AtlasPhoneFrame(
                    child: KeyedSubtree(
                      key: ValueKey(entry.id),
                      child: _frameOf(entry),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _frameOf(AtlasEntry entry) {
    if (entry.isExcluded) return AtlasExcludedCard(entry: entry);
    final frame = atlasFrames[entry.id];
    if (frame != null) return frame();
    // On the web tier no frame exists at all: say so instead of leaving a
    // placeholder that reads as "not written yet".
    return AtlasPlaceholderCard(entry: entry, desktopHint: !atlasHasRealFrames);
  }
}

class _FrameBadge extends StatelessWidget {
  const _FrameBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(context.bullShapes.badge),
      ),
      child: Text(
        label,
        style: context.bullType.caption.copyWith(color: colors.textMuted),
      ),
    );
  }
}
