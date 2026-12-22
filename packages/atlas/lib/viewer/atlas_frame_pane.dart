import 'package:bull_ui/bull_ui.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_desktop_only_frames.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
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
class AtlasFramePane extends StatefulWidget {
  const AtlasFramePane({
    required this.entry,
    this.shown,
    this.fitWidth = false,
    super.key,
  });

  final AtlasEntry? entry;
  final AtlasEntry? shown;

  /// When true, sizes the phone frame to the available width and scrolls the
  /// pane vertically instead of shrinking the whole frame to fit the height.
  final bool fitWidth;

  @override
  State<AtlasFramePane> createState() => _AtlasFramePaneState();
}

class _AtlasFramePaneState extends State<AtlasFramePane> {
  final _phoneKey = GlobalKey();
  Map<String, String> _variants = const {};
  Map<String, String> _fallbacks = const {};
  Map<String, String> _menus = const {};

  void _reportMenu(String entryId, String variantsId) {
    if (!mounted || _menus[entryId] == variantsId) return;
    setState(() => _menus = {..._menus, entryId: variantsId});
  }

  void _select(String entryId, String value) {
    setState(() => _variants = {..._variants, entryId: value});
  }

  void _reportFallback(String entryId, String value) {
    if (!mounted || _fallbacks[entryId] == value) return;
    setState(() => _fallbacks = {..._fallbacks, entryId: value});
  }

  Widget _variantMenu(String entryId, Map<String, String> options) {
    final value =
        _variants[entryId] ?? _fallbacks[entryId] ?? options.keys.first;
    return DropdownButton<String>(
      value: value,
      itemHeight: 48,
      items: [
        for (final option in options.entries)
          DropdownMenuItem(value: option.key, child: Text(option.value)),
        // A filter selection beyond the named ones is a variant of its own.
        if (!options.containsKey(value))
          DropdownMenuItem(
            value: value,
            child: Text(AtlasFixtureVariants.labelOf(entryId, value)),
          ),
      ],
      onChanged: (value) {
        if (value != null) _select(entryId, value);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final entry = widget.entry;
    final shown = widget.shown ?? entry;
    // A page can take the menu of the variants that drive what it shows.
    final menuId = shown == null ? null : _menus[shown.id] ?? shown.id;
    final options = AtlasFixtureVariants.options(
      menuId,
      _variants[menuId] ?? _fallbacks[menuId],
    );
    final header = Padding(
      padding: widget.fitWidth
          ? const EdgeInsets.fromLTRB(16, 12, 16, 8)
          : const EdgeInsets.fromLTRB(24, 18, 24, 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                shown?.title ?? 'No entry selected',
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
          if (shown != null)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (atlasFrames.containsKey(shown.id))
                  const _FrameBadge(label: 'real frame'),
                AtlasStatusBadge(status: shown.status, compact: false),
              ],
            ),
          if (shown != null && options != null)
            _variantMenu(menuId ?? shown.id, options),
        ],
      ),
    );

    final phone = entry == null
        ? const SizedBox.shrink()
        : Padding(
            padding: widget.fitWidth
                ? const EdgeInsets.fromLTRB(16, 8, 16, 24)
                : const EdgeInsets.fromLTRB(24, 8, 24, 24),
            // Keep the phone's route barriers from hiding the chrome
            // painted before it in the viewer's semantics container.
            child: Semantics(
              container: true,
              child: AtlasPhoneFrame(
                fitWidth: widget.fitWidth,
                child: KeyedSubtree(
                  key: _phoneKey,
                  child: KeyedSubtree(
                    key: ValueKey(entry.id),
                    child: AtlasFixtureSelection(
                      values: _variants,
                      onSelected: _select,
                      onFallback: _reportFallback,
                      onMenu: _reportMenu,
                      child: _frameOf(entry),
                    ),
                  ),
                ),
              ),
            ),
          );

    if (widget.fitWidth) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header, phone],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(child: phone),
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
