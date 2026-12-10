import 'package:bull_ui/bull_ui.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_desktop_only_frames.dart';
import 'package:atlas/frames/atlas_frames.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'atlas_entry_cards.dart';
import 'atlas_phone_frame.dart';
import 'atlas_status.dart';

/// The right pane: the selected entry inside a phone frame.
///
/// [entry] is the page mounted in the phone; [shown] is the entry the phone
/// currently displays, which differs once the reviewer navigates inside it. The
/// caption and the badges describe [shown] so they never contradict the screen.
class AtlasFramePane extends StatelessWidget {
  const AtlasFramePane({required this.entry, this.shown, super.key});

  final AtlasEntry? entry;
  final AtlasEntry? shown;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final entry = this.entry;
    final shown = this.shown ?? entry;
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
                      shown?.title ?? 'No entry selected',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      shown?.pathLabel ?? 'Pick an entry in the list.',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.caption.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (shown != null) ...[
                if (atlasFrames.containsKey(shown.id))
                  const _FrameBadge(label: 'real frame'),
                const SizedBox(width: 12),
                AtlasStatusBadge(status: shown.status, compact: false),
              ],
            ],
          ),
        ),
        Expanded(
          child: entry == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  // Keep the phone's route barriers from hiding the chrome
                  // painted before it in the viewer's semantics container.
                  child: Semantics(
                    container: true,
                    child: AtlasPhoneFrame(
                      child: KeyedSubtree(
                        key: ValueKey(entry.id),
                        child: _frameOf(entry),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _frameOf(AtlasEntry entry) {
    if (entry.isExcluded) return AtlasExcludedCard(entry: entry);
    return atlasFrameFor(entry) ??
        // Name the desktop build only when that build really has this page:
        // on the web tier the placeholder otherwise reads as a missing desktop
        // frame while both tiers show the same card.
        AtlasPlaceholderCard(
          entry: entry,
          desktopHint: atlasDesktopOnlyFrameIds.contains(entry.id),
        );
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
