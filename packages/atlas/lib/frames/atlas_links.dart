import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The manifest entry declared with [id], or null when the manifest has none.
AtlasEntry? atlasEntryById(String id) {
  for (final entry in atlasEntries) {
    if (entry.id == id) return entry;
  }
  return null;
}

/// Following a manifest link from inside a frame.
///
/// A frame mounts its page in a nested router that also knows every other
/// framed page (see `AtlasNavigableFrame`), so a control that names another
/// entry pushes that entry's path in the same phone and the reviewer keeps the
/// screen they came from: [back] pops it, [open] goes forward.
///
/// A target the atlas does not frame still reports its path, through the
/// frame's `_UnframedLocation`, instead of leaving the tap without an effect.
abstract final class AtlasLink {
  /// Shows the manifest entry [entryId], pushed over the current page.
  ///
  /// Throws when the id is not a manifest route with a path: a link is written
  /// against the manifest, and a renamed or shell entry is a bug in the frame.
  static void open(BuildContext context, String entryId) {
    final path = atlasEntryById(entryId)?.path;
    if (path == null) {
      throw StateError(
        '$entryId is not a manifest route with a path, so a frame cannot '
        'link to it.',
      );
    }
    GoRouter.of(context).push(path);
  }

  /// Pops the frame's nested router, back to the page it was pushed from.
  ///
  /// A link target that is itself a frame's first page has nothing beneath it:
  /// the frame's own back control then leaves the phone where it is, because
  /// the atlas has no page before the entry it was opened at.
  static void back(BuildContext context) {
    final router = GoRouter.of(context);
    if (router.canPop()) router.pop();
  }
}
